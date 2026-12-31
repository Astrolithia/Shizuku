import SwiftUI

struct CollectionView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(Library.self) private var library
    let isActivity: Bool
    let initialBookmarkTag: String?
    let discover: () -> Void

    @State private var followingScope: FollowingFeedScope = .all
    @State private var bookmarkVisibility: PixivVisibility = .public
    @State private var selectedBookmarkTag: String?

    init(
        isActivity: Bool,
        initialBookmarkTag: String? = nil,
        discover: @escaping () -> Void
    ) {
        self.isActivity = isActivity
        self.initialBookmarkTag = initialBookmarkTag
        self.discover = discover
        _selectedBookmarkTag = State(initialValue: initialBookmarkTag)
    }

    private var works: [Artwork] {
        if library.isLiveMode {
            return isActivity
                ? library.followingWorks(for: followingScope)
                : library.bookmarksWorks(visibility: bookmarkVisibility, tag: selectedBookmarkTag)
        }
        return isActivity
            ? library.offlineFollowingWorks(scope: followingScope)
            : library.offlineBookmarkedWorks(visibility: bookmarkVisibility, tag: selectedBookmarkTag)
    }

    private var displayedBookmarkTags: [BookmarkTagCount] {
        if library.isLiveMode {
            return library.bookmarkTags
        }
        return library.offlineBookmarkTags(visibility: bookmarkVisibility)
    }

    private var isLoading: Bool {
        guard library.isLiveMode else { return false }
        return isActivity
            ? library.isFollowingLoading(for: followingScope)
            : library.isBookmarksLoading(visibility: bookmarkVisibility, tag: selectedBookmarkTag)
    }

    private var isPaging: Bool {
        guard library.isLiveMode else { return false }
        return isActivity
            ? library.isFollowingPaging(for: followingScope)
            : library.isBookmarksPaging(visibility: bookmarkVisibility, tag: selectedBookmarkTag)
    }

    private var errorMessage: String? {
        guard library.isLiveMode else { return nil }
        return isActivity
            ? library.followingError(for: followingScope)
            : library.bookmarksError(visibility: bookmarkVisibility, tag: selectedBookmarkTag)
    }

    private var pagingErrorMessage: String? {
        guard library.isLiveMode else { return nil }
        return isActivity
            ? library.followingPagingError(for: followingScope)
            : library.bookmarksPagingError(visibility: bookmarkVisibility, tag: selectedBookmarkTag)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                filterBar

                if isLoading && works.isEmpty {
                    ArtworkGridSkeleton()
                        .padding(.top, 4)
                } else if let errorMessage, works.isEmpty {
                    ContentUnavailableView {
                        Label("加载失败", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(errorMessage)
                    } actions: {
                        Button("重试") {
                            Task { await retryCurrentFeed() }
                        }
                        .buttonStyle(.glass)
                        .accessibilityIdentifier("collectionRetryButton")
                    }
                    .padding(.vertical, 48)
                } else if works.isEmpty {
                    emptyStateView
                        .padding(.vertical, 48)
                } else {
                    FeedRefreshBanner(
                        isRefreshing: isLoading,
                        errorMessage: errorMessage
                    ) {
                        Task { await retryCurrentFeed() }
                    }

                    ArtworkGrid(
                        works: works,
                        isLoadingMore: isPaging,
                        pagingError: pagingErrorMessage,
                        onLoadMore: library.isLiveMode ? {
                            Task {
                                if isActivity {
                                    await library.loadMoreFollowingFeed(scope: followingScope)
                                } else {
                                    await library.loadMoreBookmarksFeed(
                                        visibility: bookmarkVisibility,
                                        tag: .some(selectedBookmarkTag)
                                    )
                                }
                            }
                        } : nil
                    )
                }
            }
            .padding(.top, 4)
        }
        .refreshable {
            guard library.isLiveMode else { return }
            if isActivity {
                await library.loadFollowingFeed(scope: followingScope, force: true)
            } else {
                await library.loadBookmarkTags(visibility: bookmarkVisibility, force: true)
                await library.loadBookmarksFeed(visibility: bookmarkVisibility, tag: .some(selectedBookmarkTag), force: true)
            }
        }
        .task(id: "\(library.isLiveMode)-\(isActivity)-\(followingScope.rawValue)-\(bookmarkVisibility.rawValue)-\(selectedBookmarkTag ?? "")") {
            guard library.isLiveMode else { return }
            if isActivity {
                await library.loadFollowingFeed(scope: followingScope)
            } else {
                await library.loadBookmarkTags(visibility: bookmarkVisibility)
                await library.loadBookmarksFeed(visibility: bookmarkVisibility, tag: .some(selectedBookmarkTag))
            }
        }
        .onChange(of: bookmarkVisibility) { _, newValue in
            selectedBookmarkTag = nil
            guard library.isLiveMode else { return }
            Task {
                await library.loadBookmarkTags(visibility: newValue, force: true)
            }
        }
        .navigationTitle(isActivity ? "动态" : (selectedBookmarkTag.map { "#\($0)" } ?? "收藏"))
        .background(.canvas)
        .toolbar {
            if !isActivity {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: MangaWatchlistRoute()) {
                        Label("漫画追更", systemImage: "books.vertical")
                    }
                    .accessibilityIdentifier("collectionWatchlistButton")
                }
            }
        }
    }

    @ViewBuilder
    private var filterBar: some View {
        let sidePadding: CGFloat = horizontalSizeClass == .regular ? 24 : 16
        if isActivity {
            HStack {
                Picker("动态范围", selection: $followingScope) {
                    ForEach(FollowingFeedScope.allCases) { scope in
                        Text(scope.title).tag(scope)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: horizontalSizeClass == .regular ? 360 : .infinity)
                .accessibilityIdentifier("followingScopePicker")

                if horizontalSizeClass == .regular {
                    Spacer()
                }
            }
            .padding(.horizontal, sidePadding)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Picker("收藏可见性", selection: $bookmarkVisibility) {
                        ForEach(PixivVisibility.allCases) { visibility in
                            Text("\(visibility.title)收藏").tag(visibility)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: horizontalSizeClass == .regular ? 320 : .infinity)
                    .accessibilityIdentifier("collectionVisibilityPicker")

                    if horizontalSizeClass == .regular {
                        Spacer()
                    }
                }
                .padding(.horizontal, sidePadding)

                if !displayedBookmarkTags.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            bookmarkFilterChip(title: "全部", isSelected: selectedBookmarkTag == nil, id: "bookmarkTagFilter-all") {
                                selectedBookmarkTag = nil
                            }
                            ForEach(displayedBookmarkTags) { tag in
                                bookmarkFilterChip(
                                    title: "#\(tag.name) (\(tag.count))",
                                    isSelected: selectedBookmarkTag == tag.name,
                                    id: "bookmarkTagFilter-\(tag.name)"
                                ) {
                                    selectedBookmarkTag = (selectedBookmarkTag == tag.name) ? nil : tag.name
                                }
                            }
                        }
                        .padding(.horizontal, sidePadding)
                    }
                    .scrollIndicators(.hidden)
                }
            }
        }
    }

    private func bookmarkFilterChip(
        title: String,
        isSelected: Bool,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .foregroundStyle(isSelected ? Color.canvas : Color.primary)
                .background {
                    if isSelected {
                        Capsule().fill(.primary)
                    } else {
                        Capsule().fill(.thinMaterial).stroke(.quaternary)
                    }
                }
                .frame(minHeight: 36)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private var emptyStateView: some View {
        if isActivity {
            ContentUnavailableView {
                Label("尚未关注画师", systemImage: "person.2")
            } description: {
                Text(
                    followingScope == .all
                        ? "在作品详情或画师主页中关注画师，就能在这里看到他们的作品。"
                        : "当前「\(followingScope.title)」筛选下暂无作品。"
                )
            } actions: {
                Button("去发现", action: discover).buttonStyle(.glass)
            }
        } else {
            ContentUnavailableView {
                Label(
                    selectedBookmarkTag == nil ? "暂无\(bookmarkVisibility.title)收藏" : "该标签下暂无收藏",
                    systemImage: bookmarkVisibility == .private ? "lock.heart" : "heart"
                )
            } description: {
                Text(
                    selectedBookmarkTag != nil
                        ? "切换其他标签或清除筛选查看全部收藏。"
                        : (library.isLiveMode
                           ? "轻点作品上的爱心或在详情页编辑收藏标签与可见性，即可同步到 Pixiv。"
                           : "轻点作品上的爱心或在详情页编辑收藏标签与可见性，即可保存在本机。")
                )
            } actions: {
                if selectedBookmarkTag != nil {
                    Button("查看全部") { selectedBookmarkTag = nil }.buttonStyle(.glass)
                } else {
                    Button("去发现", action: discover).buttonStyle(.glass)
                }
            }
        }
    }

    @MainActor
    private func retryCurrentFeed() async {
        guard library.isLiveMode else { return }
        if isActivity {
            await library.loadFollowingFeed(scope: followingScope, force: true)
        } else {
            await library.loadBookmarkTags(visibility: bookmarkVisibility, force: true)
            await library.loadBookmarksFeed(
                visibility: bookmarkVisibility,
                tag: .some(selectedBookmarkTag),
                force: true
            )
        }
    }
}
