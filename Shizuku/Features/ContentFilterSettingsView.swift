import SwiftUI

struct ContentFilterSettingsView: View {
    @Environment(AppSettings.self) private var settings

    @State private var tagInput = ""
    @State private var artistInput = ""
    @State private var artworkIDInput = ""

    var body: some View {
        @Bindable var bindableSettings = settings

        Form {
            Section {
                policyRow(title: "R-18 内容", selection: $bindableSettings.r18Policy, id: "filterR18Picker")
                policyRow(title: "R-18G 内容", selection: $bindableSettings.r18GPolicy, id: "filterR18GPicker")
                policyRow(title: "AI 生成作品", selection: $bindableSettings.aiPolicy, id: "filterAIPicker")
            } header: {
                Text("内容分级策略")
            } footer: {
                Text("选择「模糊」将在列表卡片上覆盖高斯模糊遮罩；选择「隐藏」将从列表中直接过滤。")
            }

            Section("屏蔽标签（\(settings.blockedTags.count)）") {
                HStack(spacing: 8) {
                    TextField("输入要屏蔽的标签", text: $tagInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit { addTag() }
                        .accessibilityIdentifier("blockTagField")

                    Button("添加") { addTag() }
                        .disabled(tagInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("addBlockTagButton")
                }

                ForEach(settings.blockedTags, id: \.self) { tag in
                    HStack {
                        Text("#\(tag)")
                        Spacer()
                        Button("移除", role: .destructive) {
                            settings.removeBlockedTag(tag)
                        }
                        .font(.caption)
                    }
                    .accessibilityIdentifier("blockedTagRow-\(tag)")
                }
            }

            Section("屏蔽画师（\(settings.blockedArtists.count)）") {
                HStack(spacing: 8) {
                    TextField("输入要屏蔽的画师名", text: $artistInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit { addArtist() }
                        .accessibilityIdentifier("blockArtistField")

                    Button("添加") { addArtist() }
                        .disabled(artistInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                ForEach(settings.blockedArtists) { artist in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(artist.name)
                            if let id = artist.artistID {
                                Text("ID \(id)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button("解除", role: .destructive) {
                            settings.unblockArtist(artist)
                        }
                        .font(.caption)
                    }
                }
            }

            Section("屏蔽单作品（\(settings.blockedArtworkIDs.count)）") {
                HStack(spacing: 8) {
                    TextField("输入作品数字 ID", text: $artworkIDInput)
                        .keyboardType(.numberPad)
                        .onSubmit { addArtworkID() }
                        .accessibilityIdentifier("blockArtworkIDField")

                    Button("添加") { addArtworkID() }
                        .disabled(Int(artworkIDInput.trimmingCharacters(in: .whitespacesAndNewlines)) == nil)
                }

                ForEach(settings.blockedArtworkIDs, id: \.self) { id in
                    HStack {
                        Text("作品 #\(id)")
                            .monospacedDigit()
                        Spacer()
                        Button("解除", role: .destructive) {
                            settings.unblockArtwork(id: id)
                        }
                        .font(.caption)
                    }
                }
            }

            if settings.totalBlockedRulesCount > 0 {
                Section {
                    Button("清空全部本地屏蔽规则", role: .destructive) {
                        settings.clearAllBlockRules()
                    }
                    .accessibilityIdentifier("clearAllBlockRulesButton")
                }
            }
        }
        .navigationTitle("内容过滤与屏蔽")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func policyRow(
        title: String,
        selection: Binding<ContentDisplayPolicy>,
        id: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.medium))
            Picker(title, selection: selection) {
                ForEach(ContentDisplayPolicy.allCases) { policy in
                    Text(policy.rawValue).tag(policy)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier(id)
        }
        .padding(.vertical, 2)
    }

    private func addTag() {
        settings.addBlockedTag(tagInput)
        tagInput = ""
    }

    private func addArtist() {
        settings.blockArtist(id: nil, name: artistInput)
        artistInput = ""
    }

    private func addArtworkID() {
        if let id = Int(artworkIDInput.trimmingCharacters(in: .whitespacesAndNewlines)), id > 0 {
            settings.blockArtwork(id: id)
            artworkIDInput = ""
        }
    }
}
