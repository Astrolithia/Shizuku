import SwiftUI
import UIKit

struct ArtworkDetail: View {
    @Environment(Library.self) private var library
    @Environment(AppSettings.self) private var settings
    @Environment(LocalRecordsStore.self) private var records
    @Environment(\.pixivImageLoader) private var loader

    let work: Artwork

    @State private var currentPage = 0
    @State private var viewerPresentation: ViewerRequest?
    @State private var showCommentsSheet = false
    @State private var showBookmarkEditor = false
    @State private var pendingArtistRoute: ArtistRoute?
    @State private var commentCount: Int?
    @State private var related: [Artwork] = []
    @State private var loadingRelated = false
    @State private var expandCaption = false
    @State private var isSaving = false
    @State private var toastMessage: String?
    @State private var saveError: String?

    private struct ViewerRequest: Identifiable {
        let id = UUID()
        let page: Int
    }

    private var pages: [ArtworkMedia] {
        work.allPages
    }

    private var parsedCaption: AttributedString? {
        PixivHTMLParser.attributedCaption(from: work.caption)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: -26) {
                heroMediaSection

                VStack(alignment: .leading, spacing: 16) {
                    headerSection
                    badgesSection
                    ArtistRow(work: work)

                    if let parsedCaption {
                        captionSection(parsedCaption)
                    }

                    if pages.count > 1 && !work.isUgoira {
                        pagesPreviewStrip
                    }

                    socialActionsRow

                    Divider()

                    if !work.tags.isEmpty {
                        ScrollView(.horizontal) {
                            HStack(spacing: 22) {
                                ForEach(work.tags, id: \.self) { tag in
                                    NavigationLink("#\(tag)", value: tag).font(.subheadline.bold())
                                }
                            }.frame(minHeight: 44)
                        }.scrollIndicators(.hidden)
                    }

                    Text("相关作品").font(.title3.bold())
                }
                .padding(20)
                .background(.regularMaterial, in: .rect(cornerRadius: 26))
                .overlay { RoundedRectangle(cornerRadius: 26).strokeBorder(.quaternary) }
            }

            if loadingRelated && related.isEmpty {
                ProgressView()
                    .padding(.vertical, 32)
            } else if !related.isEmpty {
                ArtworkGrid(works: related)
            }
        }
        .overlay(alignment: .bottom) {
            if let toastMessage {
                Text(toastMessage)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.black.opacity(0.78), in: .capsule)
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .task(id: "\(library.isLiveMode)-\(work.id)") {
            currentPage = 0
            records.recordVisit(work)
            loadingRelated = true
            async let relatedTask = library.relatedWorks(for: work)
            async let commentTask = try? library.loadComments(for: work.id)
            related = await relatedTask
            commentCount = await commentTask?.totalComments
            loadingRelated = false
        }
        .background(.canvas).ignoresSafeArea(edges: .top)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                saveToolbarButton
                ShareLink(item: work.pixivWebURL) {
                    Label("分享", systemImage: "square.and.arrow.up")
                }
                if !work.isUgoira {
                    Button("全屏", systemImage: "arrow.up.left.and.arrow.down.right") {
                        viewerPresentation = ViewerRequest(page: currentPage)
                    }
                    .accessibilityIdentifier("detailFullscreenButton")
                }
                Menu {
                    Button("屏蔽此作品", systemImage: "eye.slash", role: .destructive) {
                        settings.blockArtwork(id: work.id)
                        showToast("已屏蔽作品 #\(work.id)")
                    }
                    Button("屏蔽画师「\(work.artist)」", systemImage: "person.slash", role: .destructive) {
                        settings.blockArtist(id: work.artistID, name: work.artist)
                        showToast("已屏蔽画师「\(work.artist)」")
                    }
                    if let firstTag = work.tags.first {
                        Button("屏蔽标签 #\(firstTag)", systemImage: "tag.slash") {
                            settings.addBlockedTag(firstTag)
                            showToast("已屏蔽标签 #\(firstTag)")
                        }
                    }
                } label: {
                    Label("更多操作", systemImage: "ellipsis.circle")
                }
                .accessibilityIdentifier("detailMoreMenu")
            }
        }
        .fullScreenCover(item: $viewerPresentation) { request in
            ArtworkViewerView(work: work, initialPage: request.page)
        }
        .sheet(isPresented: $showCommentsSheet, onDismiss: {
            Task {
                commentCount = (try? await library.loadComments(for: work.id))?.totalComments
            }
        }) {
            CommentsSheet(work: work) { route in
                pendingArtistRoute = route
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showBookmarkEditor) {
            BookmarkEditorSheet(work: work) { message in
                showToast(message)
            }
            .presentationDetents([.medium, .large])
        }
        .navigationDestination(item: $pendingArtistRoute) { route in
            ArtistProfileView(route: route)
        }
        .alert(
            "保存失败",
            isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            )
        ) {
            Button("好", role: .cancel) { saveError = nil }
        } message: {
            Text(saveError ?? "")
        }
    }

    @ViewBuilder
    private var heroMediaSection: some View {
        if work.isUgoira {
            UgoiraPlayerView(work: work) { frameImage in
                Task { await saveFrame(frameImage) }
            }
        } else {
            let safeIndex = min(currentPage, max(pages.count - 1, 0))
            ZStack(alignment: .bottomTrailing) {
                Button {
                    viewerPresentation = ViewerRequest(page: safeIndex)
                } label: {
                    FullArtworkImage(media: pages[safeIndex])
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("全屏查看作品")
                .accessibilityIdentifier("detailHeroImage")

                if pages.count > 1 {
                    Text("\(safeIndex + 1) / \(pages.count)")
                        .font(.caption.bold()).monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.black.opacity(0.6), in: .capsule)
                        .padding(.trailing, 16)
                        .padding(.bottom, 38)
                        .accessibilityIdentifier("detailPageIndicator")
                }
            }
        }
    }

    private var headerSection: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(work.title).font(.title.bold())
                HStack(spacing: 6) {
                    Text(primaryMetadataText)
                    Button {
                        UIPasteboard.general.string = String(work.id)
                        showToast("已复制作品 ID：\(work.id)")
                    } label: {
                        Label("ID \(work.id)", systemImage: "doc.on.doc")
                            .labelStyle(.titleOnly)
                            .underline()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("复制作品 ID \(work.id)")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            Spacer()
            BookmarkButton(work: work) {
                showBookmarkEditor = true
            }
        }
    }

    private var socialActionsRow: some View {
        HStack(spacing: 10) {
            Button {
                showCommentsSheet = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "bubble.left.and.bubble.right")
                    Text(commentCount.map { $0 > 0 ? "评论 (\($0))" : "评论" } ?? "评论")
                }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(.thinMaterial, in: .rect(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary, lineWidth: 0.6) }
                .contentShape(.rect(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("openCommentsButton")

            Button {
                showBookmarkEditor = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "tag")
                    Text("收藏标签与可见性")
                }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(.thinMaterial, in: .rect(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary, lineWidth: 0.6) }
                .contentShape(.rect(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("editBookmarkButton")
        }
    }

    @ViewBuilder
    private var badgesSection: some View {
        let items = metadataBadges
        if !items.isEmpty || work.series != nil {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    if let series = work.series {
                        NavigationLink(value: MangaSeriesRoute(id: series.id, title: series.title)) {
                            HStack(spacing: 4) {
                                Image(systemName: "books.vertical")
                                Text("系列：\(series.title)")
                                Image(systemName: "chevron.right").font(.caption2.bold())
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.indigo)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.indigo.opacity(0.14), in: .capsule)
                            .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("openMangaSeriesButton")
                    }

                    ForEach(items, id: \.label) { item in
                        Label(item.label, systemImage: item.symbol)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(item.tint)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(item.tint.opacity(0.12), in: .capsule)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private func captionSection(_ caption: AttributedString) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(caption)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(expandCaption ? nil : 4)
                .textSelection(.enabled)
                .accessibilityIdentifier("detailCaption")

            if String(caption.characters).count > 90 || String(caption.characters).contains("\n") {
                Button(expandCaption ? "收起简介" : "展开全部简介") {
                    withAnimation(.snappy) { expandCaption.toggle() }
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
            }
        }
    }

    private var pagesPreviewStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("共 \(pages.count) 页").font(.subheadline.bold())
                Spacer()
                Button("全屏翻页查看") {
                    viewerPresentation = ViewerRequest(page: currentPage)
                }
                .font(.caption.weight(.semibold))
                .accessibilityIdentifier("openMultiPageViewer")
            }

            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(Array(pages.enumerated()), id: \.offset) { index, media in
                        Button {
                            withAnimation(.snappy) { currentPage = index }
                        } label: {
                            ZStack(alignment: .bottomTrailing) {
                                CroppedImage(media: media)
                                    .frame(width: 62, height: 82)
                                    .clipShape(.rect(cornerRadius: 10))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 10)
                                            .stroke(index == currentPage ? Color.primary : Color.clear, lineWidth: 2)
                                    }
                                Text("\(index + 1)")
                                    .font(.caption2.bold()).monospacedDigit()
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(.black.opacity(0.6), in: .capsule)
                                    .padding(4)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("第 \(index + 1) 页")
                        .accessibilityAddTraits(index == currentPage ? .isSelected : [])
                        .accessibilityIdentifier("detailPageThumb-\(index)")
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    @ViewBuilder
    private var saveToolbarButton: some View {
        if pages.count > 1 && !work.isUgoira {
            Menu {
                Button("保存当前页（第 \(currentPage + 1) 页）", systemImage: "square.and.arrow.down") {
                    Task { await saveCurrentPage() }
                }
                Button("保存全部 \(pages.count) 张原图", systemImage: "square.and.arrow.down.on.square") {
                    Task { await saveAllPages() }
                }
            } label: {
                if isSaving {
                    ProgressView()
                } else {
                    Label("保存原图", systemImage: "square.and.arrow.down")
                }
            }
            .disabled(isSaving)
            .accessibilityIdentifier("detailSaveButton")
        } else {
            Button {
                Task { await saveCurrentPage() }
            } label: {
                if isSaving {
                    ProgressView()
                } else {
                    Label("保存原图", systemImage: "square.and.arrow.down")
                }
            }
            .disabled(isSaving)
            .accessibilityIdentifier("detailSaveButton")
        }
    }

    private var primaryMetadataText: String {
        var parts: [String] = []
        if !work.date.isEmpty { parts.append(work.date) }
        if !library.isLiveMode { parts.append("离线示例") }
        return parts.joined(separator: "  ·  ")
    }

    private struct BadgeItem {
        let label: String
        let symbol: String
        let tint: Color
    }

    private var metadataBadges: [BadgeItem] {
        var items: [BadgeItem] = []
        if work.isUgoira {
            items.append(BadgeItem(label: "动图", symbol: "play.circle.fill", tint: .blue))
        }
        if work.xRestrict == 1 {
            items.append(BadgeItem(label: "R-18", symbol: "exclamationmark.shield.fill", tint: .red))
        } else if work.xRestrict == 2 {
            items.append(BadgeItem(label: "R-18G", symbol: "exclamationmark.shield.fill", tint: .red))
        }
        if work.isAIGenerated {
            items.append(BadgeItem(label: "AI 生成", symbol: "sparkles", tint: .purple))
        }
        if work.width > 0 && work.height > 0 {
            items.append(BadgeItem(label: "\(work.width) × \(work.height)", symbol: "aspectratio", tint: .secondary))
        }
        if work.totalViews > 0 {
            items.append(BadgeItem(label: "\(work.totalViews) 浏览", symbol: "eye", tint: .secondary))
        }
        if work.totalBookmarks > 0 {
            items.append(BadgeItem(label: "\(work.totalBookmarks) 收藏", symbol: "heart", tint: .pink))
        }
        return items
    }

    @MainActor
    private func saveCurrentPage() async {
        let safeIndex = min(currentPage, max(pages.count - 1, 0))
        guard pages.indices.contains(safeIndex), !isSaving else { return }
        isSaving = true
        let taskID = records.beginDownload(for: work, totalCount: 1)
        defer { isSaving = false }
        do {
            try await PhotoSaveService.save(media: pages[safeIndex], using: loader)
            records.markDownloadSucceeded(taskID: taskID, savedCount: 1)
            showToast("已保存原图到相册")
        } catch {
            records.markDownloadFailed(taskID: taskID, error: error.localizedDescription)
            saveError = error.localizedDescription
        }
    }

    @MainActor
    private func saveAllPages() async {
        guard !isSaving else { return }
        isSaving = true
        let taskID = records.beginDownload(for: work, totalCount: pages.count)
        defer { isSaving = false }
        do {
            let count = try await PhotoSaveService.saveAll(pages: pages, using: loader)
            records.markDownloadSucceeded(taskID: taskID, savedCount: count)
            showToast("已保存全部 \(count) 张原图到相册")
        } catch {
            records.markDownloadFailed(taskID: taskID, error: error.localizedDescription)
            saveError = error.localizedDescription
        }
    }

    @MainActor
    private func saveFrame(_ image: CGImage) async {
        guard !isSaving else { return }
        isSaving = true
        let taskID = records.beginDownload(for: work, totalCount: 1)
        defer { isSaving = false }
        do {
            try await PhotoSaveService.save(cgImage: image)
            records.markDownloadSucceeded(taskID: taskID, savedCount: 1)
            showToast("已保存当前动图帧到相册")
        } catch {
            records.markDownloadFailed(taskID: taskID, error: error.localizedDescription)
            saveError = error.localizedDescription
        }
    }

    @MainActor
    private func showToast(_ text: String) {
        withAnimation(.easeInOut) { toastMessage = text }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation(.easeInOut) {
                if toastMessage == text { toastMessage = nil }
            }
        }
    }
}

private struct ArtistRow: View {
    @Environment(Library.self) private var library
    let work: Artwork

    var body: some View {
        let following = library.isFollowing(work)
        let visibility = library.followVisibility(userID: work.artistID, artistName: work.artist)
        HStack {
            NavigationLink(value: ArtistRoute(work: work)) {
                HStack {
                    Avatar(work: work, size: 44)
                    Text(work.artist).font(.headline)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("openArtistProfile")

            Spacer()

            Button { library.toggleFollowing(work) } label: {
                Label(
                    following ? (visibility == .private ? "私密关注" : "已关注") : "关注",
                    systemImage: following ? (visibility == .private ? "lock.fill" : "checkmark") : "plus"
                )
                .font(.subheadline.bold()).padding(.horizontal, 14).padding(.vertical, 10)
                .foregroundStyle(.canvas).background(.primary, in: .capsule)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("follow")
            .contextMenu {
                Button {
                    Task {
                        await library.setFollow(
                            userID: work.artistID,
                            artistName: work.artist,
                            followed: true,
                            visibility: .public
                        )
                    }
                } label: {
                    Label("公开关注", systemImage: "globe")
                }
                Button {
                    Task {
                        await library.setFollow(
                            userID: work.artistID,
                            artistName: work.artist,
                            followed: true,
                            visibility: .private
                        )
                    }
                } label: {
                    Label("非公开关注（私密）", systemImage: "lock")
                }
                if following {
                    Button(role: .destructive) {
                        Task {
                            await library.setFollow(
                                userID: work.artistID,
                                artistName: work.artist,
                                followed: false,
                                visibility: .public
                            )
                        }
                    } label: {
                        Label("取消关注", systemImage: "person.badge.minus")
                    }
                }
            }
        }
    }
}
