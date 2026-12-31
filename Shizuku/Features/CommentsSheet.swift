import SwiftUI

struct CommentsSheet: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss

    let work: Artwork
    var embedded: Bool = false
    var onSelectArtist: ((ArtistRoute) -> Void)?
    var onCommentCountChanged: ((Int) -> Void)? = nil

    @State private var comments: [ArtworkComment] = []
    @State private var totalComments = 0
    @State private var nextURL: URL?
    @State private var isLoading = false
    @State private var isPaging = false
    @State private var errorMessage: String?

    @State private var repliesByComment: [Int: [ArtworkComment]] = [:]
    @State private var expandedReplies: Set<Int> = []
    @State private var loadingReplies: Set<Int> = []

    @State private var replyTarget: ArtworkComment?
    @State private var draft = ""
    @State private var isPosting = false
    @State private var postError: String?

    var body: some View {
        Group {
            if embedded {
                VStack(spacing: 0) {
                    embeddedContentList
                    Divider()
                    composerBar
                }
            } else {
                NavigationStack {
                    VStack(spacing: 0) {
                        contentList
                        Divider()
                        composerBar
                    }
                    .background(.canvas)
                    .navigationTitle(totalComments > 0 ? "评论（\(totalComments)）" : "评论")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("完成") { dismiss() }
                                .accessibilityIdentifier("closeCommentsSheet")
                        }
                    }
                }
            }
        }
        .task(id: "\(work.id)-\(library.isLiveMode)") {
            await loadComments()
        }
        .alert(
            "发送失败",
            isPresented: Binding(
                get: { postError != nil },
                set: { if !$0 { postError = nil } }
            )
        ) {
            Button("好", role: .cancel) { postError = nil }
        } message: {
            Text(postError ?? "")
        }
    }

    @ViewBuilder
    private var embeddedContentList: some View {
        if isLoading && comments.isEmpty {
            ProgressView("正在加载评论…")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
        } else if let errorMessage, comments.isEmpty {
            ContentUnavailableView {
                Label("加载评论失败", systemImage: "wifi.exclamationmark")
            } description: {
                Text(errorMessage)
            } actions: {
                Button("重试") { Task { await loadComments() } }
                    .buttonStyle(.glass)
            }
            .padding(.vertical, 20)
        } else if comments.isEmpty {
            ContentUnavailableView(
                "还没有评论",
                systemImage: "bubble.left.and.bubble.right",
                description: Text("来发表第一条评论吧。")
            )
            .padding(.vertical, 24)
        } else {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(Array(comments.enumerated()), id: \.element.id) { index, item in
                    commentRow(item, isReply: false)
                        .onAppear {
                            if index >= max(comments.count - 3, 0) {
                                Task { await loadMoreComments() }
                            }
                        }
                }

                if isPaging {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
            }
            .padding(.vertical, 10)
        }
    }

    @ViewBuilder
    private var contentList: some View {
        if isLoading && comments.isEmpty {
            ProgressView("正在加载评论…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let errorMessage, comments.isEmpty {
            ContentUnavailableView {
                Label("加载评论失败", systemImage: "wifi.exclamationmark")
            } description: {
                Text(errorMessage)
            } actions: {
                Button("重试") { Task { await loadComments() } }
                    .buttonStyle(.glass)
            }
        } else if comments.isEmpty {
            ContentUnavailableView(
                "还没有评论",
                systemImage: "bubble.left.and.bubble.right",
                description: Text("来发表第一条评论吧。")
            )
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(comments.enumerated()), id: \.element.id) { index, item in
                        commentRow(item, isReply: false)
                            .onAppear {
                                if index >= max(comments.count - 3, 0) {
                                    Task { await loadMoreComments() }
                                }
                            }
                    }

                    if isPaging {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                }
                .padding(16)
            }
            .refreshable {
                await loadComments()
            }
        }
    }

    private func commentRow(_ item: ArtworkComment, isReply: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            commentCard(item, isReply: isReply)

            if !isReply && expandedReplies.contains(item.id),
               let replies = repliesByComment[item.id], !replies.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(replies) { reply in
                        commentCard(reply, isReply: true)
                    }
                }
                .padding(.leading, 36)
                .padding(.top, 4)
            }
        }
    }

    private func commentCard(_ item: ArtworkComment, isReply: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                if !embedded { dismiss() }
                onSelectArtist?(item.authorRoute)
            } label: {
                Group {
                    if let avatar = item.userAvatar {
                        CroppedImage(media: avatar)
                    } else {
                        Circle()
                            .fill(.quaternary)
                            .overlay {
                                Text(String(item.userName.prefix(1)))
                                    .font(.caption.bold())
                                    .foregroundStyle(.secondary)
                            }
                    }
                }
                .frame(width: isReply ? 28 : 34, height: isReply ? 28 : 34)
                .clipShape(.circle)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(item.userName)
                        .font(.subheadline.bold())
                        .lineLimit(1)
                    Text(item.date)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                if let parentUser = item.parentUserName, let parentText = item.parentCommentText {
                    Text("回复 @\(parentUser)：\(parentText)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 8))
                }

                if !item.text.isEmpty {
                    Text(item.text)
                        .font(.subheadline)
                        .textSelection(.enabled)
                }

                if let stampURL = item.stampURL {
                    CroppedImage(media: .remote(preview: stampURL, full: stampURL))
                        .frame(width: 72, height: 72)
                        .clipShape(.rect(cornerRadius: 10))
                }

                HStack(spacing: 14) {
                    Button("回复") {
                        replyTarget = item
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("replyComment-\(item.id)")

                    if !isReply && item.hasReplies {
                        Button {
                            Task { await toggleReplies(for: item) }
                        } label: {
                            if loadingReplies.contains(item.id) {
                                ProgressView().controlSize(.mini)
                            } else {
                                Text(expandedReplies.contains(item.id) ? "收起回复" : "查看回复")
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tint)
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("toggleReplies-\(item.id)")
                    }
                }
                .padding(.top, 2)
            }

            Spacer(minLength: 0)
        }
        .padding(isReply ? 10 : 12)
        .background(isReply ? AnyShapeStyle(.thinMaterial) : AnyShapeStyle(.regularMaterial), in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.quaternary, lineWidth: 0.5) }
    }

    private var composerBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let replyTarget {
                HStack(spacing: 6) {
                    Text("正在回复 @\(replyTarget.userName)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Button("取消") {
                        self.replyTarget = nil
                    }
                    .font(.caption.weight(.semibold))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.thinMaterial, in: .capsule)
            }

            HStack(spacing: 8) {
                TextField(
                    replyTarget == nil ? "写下你的评论…" : "回复 @\(replyTarget!.userName)…",
                    text: $draft,
                    axis: .vertical
                )
                .lineLimit(1...4)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(.thinMaterial, in: .rect(cornerRadius: 16))
                .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.quaternary) }
                .accessibilityIdentifier("commentInputField")

                Button {
                    Task { await submitComment() }
                } label: {
                    if isPosting {
                        ProgressView()
                            .frame(width: 22, height: 22)
                    } else {
                        Image(systemName: "arrow.up")
                            .font(.subheadline.bold())
                            .frame(width: 22, height: 22)
                    }
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.circle)
                .disabled(isPosting || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("发送评论")
                .accessibilityIdentifier("submitCommentButton")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    @MainActor
    private func loadComments() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let page = try await library.loadComments(for: work.id)
            comments = page.comments
            totalComments = page.totalComments
            nextURL = page.nextURL
            onCommentCountChanged?(page.totalComments)
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func loadMoreComments() async {
        guard let nextURL, !isPaging, !isLoading else { return }
        isPaging = true
        defer { isPaging = false }

        do {
            let page = try await library.loadNextComments(url: nextURL)
            var seen = Set(comments.map(\.id))
            comments.append(contentsOf: page.comments.filter { seen.insert($0.id).inserted })
            self.nextURL = page.nextURL
        } catch {
            return
        }
    }

    @MainActor
    private func toggleReplies(for item: ArtworkComment) async {
        if expandedReplies.contains(item.id) {
            expandedReplies.remove(item.id)
            return
        }
        if repliesByComment[item.id] != nil {
            expandedReplies.insert(item.id)
            return
        }
        loadingReplies.insert(item.id)
        defer { loadingReplies.remove(item.id) }

        do {
            let page = try await library.loadCommentReplies(commentID: item.id)
            repliesByComment[item.id] = page.comments
            expandedReplies.insert(item.id)
        } catch {
            postError = error.localizedDescription
        }
    }

    @MainActor
    private func submitComment() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isPosting else { return }
        isPosting = true
        defer { isPosting = false }

        let parentID = replyTarget?.id
        do {
            try await library.postComment(for: work.id, text: text, parentCommentID: parentID)
            draft = ""
            replyTarget = nil
            await loadComments()
            if let parentID {
                let page = try await library.loadCommentReplies(commentID: parentID)
                repliesByComment[parentID] = page.comments
                expandedReplies.insert(parentID)
            }
        } catch is CancellationError {
            return
        } catch {
            postError = error.localizedDescription
        }
    }
}
