import SwiftUI

struct BookmarkEditorSheet: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss

    let work: Artwork
    var onSaved: ((String) -> Void)?

    @State private var isLoading = false
    @State private var isBookmarked = false
    @State private var visibility: PixivVisibility = .public
    @State private var tagOptions: [BookmarkTagOption] = []
    @State private var customTagInput = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    private var selectedTagNames: [String] {
        tagOptions.filter(\.isRegistered).map(\.name)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("可见性") {
                    Picker("收藏可见性", selection: $visibility) {
                        ForEach(PixivVisibility.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("bookmarkVisibilityPicker")
                }

                Section {
                    HStack(spacing: 8) {
                        TextField("输入自定义收藏标签", text: $customTagInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit { addCustomTags() }
                            .accessibilityIdentifier("customBookmarkTagField")

                        Button("添加") { addCustomTags() }
                            .disabled(customTagInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .accessibilityIdentifier("addCustomBookmarkTagButton")
                    }

                    if isLoading && tagOptions.isEmpty {
                        HStack {
                            Spacer()
                            ProgressView("正在读取收藏详情…")
                            Spacer()
                        }
                        .padding(.vertical, 8)
                    } else if tagOptions.isEmpty {
                        Text("暂无可选标签，你可以在上方添加自定义收藏标签。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach($tagOptions) { $option in
                            Button {
                                option.isRegistered.toggle()
                            } label: {
                                HStack {
                                    Text("#\(option.name)")
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if option.isRegistered {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(.tint)
                                    } else {
                                        Image(systemName: "circle")
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("bookmarkTagOption-\(option.name)")
                        }
                    }
                } header: {
                    Text("收藏标签（已选 \(selectedTagNames.count)）")
                } footer: {
                    Text("Pixiv 支持按标签整理公开与非公开收藏，最多可同时附加多个标签。")
                }

                if isBookmarked {
                    Section {
                        Button("取消收藏", role: .destructive) {
                            Task { await removeBookmark() }
                        }
                        .disabled(isSaving)
                        .accessibilityIdentifier("removeBookmarkButton")
                    }
                }
            }
            .navigationTitle("编辑收藏")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text("保存").bold()
                        }
                    }
                    .disabled(isSaving)
                    .accessibilityIdentifier("saveBookmarkButton")
                }
            }
        }
        .task(id: work.id) {
            await loadDetail()
        }
        .alert(
            "操作失败",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("好", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func addCustomTags() {
        let separators = CharacterSet(charactersIn: ",，、 \n\t")
        let parts = customTagInput
            .components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !parts.isEmpty else { return }

        for name in parts {
            if let index = tagOptions.firstIndex(where: { $0.name == name }) {
                tagOptions[index].isRegistered = true
            } else {
                tagOptions.insert(BookmarkTagOption(name: name, isRegistered: true), at: 0)
            }
        }
        customTagInput = ""
    }

    @MainActor
    private func loadDetail() async {
        isLoading = true
        defer { isLoading = false }

        do {
            let detail = try await library.bookmarkDetail(for: work)
            isBookmarked = detail.isBookmarked
            visibility = detail.visibility
            tagOptions = detail.tags
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
            tagOptions = work.tags.map { BookmarkTagOption(name: $0, isRegistered: false) }
        }
    }

    @MainActor
    private func save() async {
        addCustomTags()
        isSaving = true
        defer { isSaving = false }

        do {
            try await library.saveBookmark(
                for: work,
                visibility: visibility,
                tags: selectedTagNames
            )
            let label = visibility == .private ? "已保存到非公开收藏" : "已保存到公开收藏"
            onSaved?(label)
            dismiss()
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func removeBookmark() async {
        isSaving = true
        defer { isSaving = false }

        do {
            try await library.removeBookmark(for: work)
            onSaved?("已取消收藏")
            dismiss()
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
