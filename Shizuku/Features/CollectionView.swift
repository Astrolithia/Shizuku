import SwiftUI

struct CollectionView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(Library.self) private var library
    let isActivity: Bool
    let initialBookmarkTag: String?
    let discover: () -> Void

    @State private var followingScope: FollowingFeedScope = .all
    @State private var bookmarkVisibility: PixivVisibility = .public
    @State private var selectedBookmarkTag: String?
    @State private var scrolledPageID: String?
    @State private var scrollProgress: CGFloat = 0
    @State private var hapticSelectionTick = 0

    init(
        isActivity: Bool,
        initialBookmarkTag: String? = nil,
        discover: @escaping () -> Void
    ) {
        self.isActivity = isActivity
        self.initialBookmarkTag = initialBookmarkTag
        self.discover = discover
        _selectedBookmarkTag = State(initialValue: initialBookmarkTag)
        _scrolledPageID = State(initialValue: isActivity ? FollowingFeedScope.all.rawValue : PixivVisibility.public.rawValue)
    }

    private var sidePadding: CGFloat {
        horizontalSizeClass == .regular ? 24 : 16
    }

    private var tabOptions: [EditorialTabOption] {
        if isActivity {
            return FollowingFeedScope.allCases.map { scope in
                EditorialTabOption(
                    id: scope.rawValue,
                    title: scope.title,
                    systemImage: scope == .private ? "lock.fill" : nil,
                    accessibilityIdentifier: "followingScopeTab-\(scope.rawValue)"
                )
            }
        }
        return PixivVisibility.allCases.map { visibility in
            EditorialTabOption(
                id: visibility.rawValue,
                title: "\(visibility.title)收藏",
                systemImage: visibility == .private ? "lock.fill" : nil,
                accessibilityIdentifier: "collectionVisibilityTab-\(visibility.rawValue)"
            )
        }
    }

    private var activeTabID: String {
        isActivity ? followingScope.rawValue : bookmarkVisibility.rawValue
    }

    private var displayedBookmarkTags: [BookmarkTagCount] {
        if library.isLiveMode {
            return library.bookmarkTags
        }
        return library.offlineBookmarkTags(visibility: bookmarkVisibility)
    }

    var body: some View {
        VStack(spacing: 0) {
            filterHeader

            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    if isActivity {
                        ForEach(FollowingFeedScope.allCases) { scope in
                            activityPage(for: scope)
                                .containerRelativeFrame(.horizontal)
                                .id(scope.rawValue)
                                .accessibilityHidden(followingScope != scope)
                        }
                    } else {
                        ForEach(PixivVisibility.allCases) { visibility in
                            bookmarkPage(for: visibility)
                                .containerRelativeFrame(.horizontal)
                                .id(visibility.rawValue)
                                .accessibilityHidden(bookmarkVisibility != visibility)
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $scrolledPageID)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                let width = geometry.containerSize.width
                guard width > 1 else { return 0 }
                return (geometry.contentOffset.x + geometry.contentInsets.leading) / width
            } action: { _, newProgress in
                scrollProgress = newProgress
            }
            .accessibilityIdentifier(isActivity ? "followingSwipePager" : "bookmarksSwipePager")
        }
        .background(.canvas)
        .sensoryFeedback(.selection, trigger: hapticSelectionTick)
        .onChange(of: scrolledPageID) { _, newID in
            guard let newID else { return }
            if isActivity {
                if let nextScope = FollowingFeedScope(rawValue: newID), nextScope != followingScope {
                    followingScope = nextScope
                    hapticSelectionTick += 1
                }
            } else {
                if let nextVisibility = PixivVisibility(rawValue: newID), nextVisibility != bookmarkVisibility {
                    bookmarkVisibility = nextVisibility
                    hapticSelectionTick += 1
                }
            }
        }
        .onChange(of: bookmarkVisibility) { _, newValue in
            selectedBookmarkTag = nil
            guard library.isLiveMode else { return }
            Task {
                await library.loadBookmarkTags(visibility: newValue, force: true)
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
        .navigationTitle(isActivity ? "动态" : (selectedBookmarkTag.map { "#\($0)" } ?? "收藏"))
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

    // MARK: - Editorial Underline Header & Bookmark Tag Strip

    private var filterHeader: some View {
        VStack(alignment: .leading, spacing: 0) {
            EditorialUnderlineTabBar(
                options: tabOptions,
                selectedID: activeTabID,
                progress: scrollProgress,
                horizontalPadding: sidePadding,
                containerIdentifier: isActivity ? "followingScopePicker" : "collectionVisibilityPicker"
            ) { option in
                selectTab(id: option.id)
            }

            if !isActivity && !displayedBookmarkTags.isEmpty {
                ScrollView(.horizontal) {
                    GlassEffectContainer(spacing: 8) {
                        HStack(spacing: 8) {
                            bookmarkFilterChip(
                                title: "全部",
                                isSelected: selectedBookmarkTag == nil,
                                id: "bookmarkTagFilter-all"
                            ) {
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
                    }
                    .padding(.horizontal, sidePadding)
                    .padding(.vertical, 8)
                }
                .scrollIndicators(.hidden)
                .accessibilityIdentifier("bookmarkTagFilterStrip")
            }
        }
        .background(.canvas)
    }

    private func selectTab(id: String) {
        if scrolledPageID != id {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) {
                scrolledPageID = id
            }
        }
        if isActivity, let scope = FollowingFeedScope(rawValue: id), scope != followingScope {
            followingScope = scope
            hapticSelectionTick += 1
        } else if !isActivity, let visibility = PixivVisibility(rawValue: id), visibility != bookmarkVisibility {
            bookmarkVisibility = visibility
            hapticSelectionTick += 1
        }
    }

    // MARK: - Per-Tab Independent Vertical Feed Pages

    private func activityPage(for scope: FollowingFeedScope) -> some View {
        let works = library.isLiveMode
            ? library.followingWorks(for: scope)
            : library.offlineFollowingWorks(scope: scope)
        let isLoading = library.isLiveMode && library.isFollowingLoading(for: scope)
        let isPaging = library.isLiveMode && library.isFollowingPaging(for: scope)
        let errorMessage = library.isLiveMode ? library.followingError(for: scope) : nil
        let pagingErrorMessage = library.isLiveMode ? library.followingPagingError(for: scope) : nil

        return ScrollView {
            VStack(spacing: 12) {
                if isLoading && works.isEmpty {
                    ArtworkGridSkeleton()
                        .padding(.top, 8)
                } else if let errorMessage, works.isEmpty {
                    ContentUnavailableView {
                        Label("加载失败", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(errorMessage)
                    } actions: {
                        Button("重试") {
                            Task { await library.loadFollowingFeed(scope: scope, force: true) }
                        }
                        .buttonStyle(.glass)
                        .accessibilityIdentifier("collectionRetryButton")
                    }
                    .padding(.vertical, 48)
                } else if works.isEmpty {
                    activityEmptyState(for: scope)
                        .padding(.vertical, 48)
                } else {
                    FeedRefreshBanner(
                        isRefreshing: isLoading,
                        errorMessage: errorMessage
                    ) {
                        Task { await library.loadFollowingFeed(scope: scope, force: true) }
                    }

                    ArtworkGrid(
                        works: works,
                        isLoadingMore: isPaging,
                        pagingError: pagingErrorMessage,
                        onLoadMore: library.isLiveMode ? {
                            Task { await library.loadMoreFollowingFeed(scope: scope) }
                        } : nil
                    )
                }
            }
            .padding(.top, 10)
            .padding(.bottom, 16)
        }
        .refreshable {
            guard library.isLiveMode else { return }
            await library.loadFollowingFeed(scope: scope, force: true)
        }
    }

    private func bookmarkPage(for visibility: PixivVisibility) -> some View {
        let activeTag: String? = (visibility == bookmarkVisibility) ? selectedBookmarkTag : nil
        let works = library.isLiveMode
            ? library.bookmarksWorks(visibility: visibility, tag: activeTag)
            : library.offlineBookmarkedWorks(visibility: visibility, tag: activeTag)
        let isLoading = library.isLiveMode && library.isBookmarksLoading(visibility: visibility, tag: activeTag)
        let isPaging = library.isLiveMode && library.isBookmarksPaging(visibility: visibility, tag: activeTag)
        let errorMessage = library.isLiveMode ? library.bookmarksError(visibility: visibility, tag: activeTag) : nil
        let pagingErrorMessage = library.isLiveMode ? library.bookmarksPagingError(visibility: visibility, tag: activeTag) : nil

        return ScrollView {
            VStack(spacing: 12) {
                if isLoading && works.isEmpty {
                    ArtworkGridSkeleton()
                        .padding(.top, 8)
                } else if let errorMessage, works.isEmpty {
                    ContentUnavailableView {
                        Label("加载失败", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(errorMessage)
                    } actions: {
                        Button("重试") {
                            Task {
                                await library.loadBookmarkTags(visibility: visibility, force: true)
                                await library.loadBookmarksFeed(visibility: visibility, tag: .some(activeTag), force: true)
                            }
                        }
                        .buttonStyle(.glass)
                        .accessibilityIdentifier("collectionRetryButton")
                    }
                    .padding(.vertical, 48)
                } else if works.isEmpty {
                    bookmarkEmptyState(for: visibility, tag: activeTag)
                        .padding(.vertical, 48)
                } else {
                    FeedRefreshBanner(
                        isRefreshing: isLoading,
                        errorMessage: errorMessage
                    ) {
                        Task {
                            await library.loadBookmarkTags(visibility: visibility, force: true)
                            await library.loadBookmarksFeed(visibility: visibility, tag: .some(activeTag), force: true)
                        }
                    }

                    ArtworkGrid(
                        works: works,
                        isLoadingMore: isPaging,
                        pagingError: pagingErrorMessage,
                        onLoadMore: library.isLiveMode ? {
                            Task {
                                await library.loadMoreBookmarksFeed(
                                    visibility: visibility,
                                    tag: .some(activeTag)
                                )
                            }
                        } : nil
                    )
                }
            }
            .padding(.top, displayedBookmarkTags.isEmpty ? 10 : 4)
            .padding(.bottom, 16)
        }
        .refreshable {
            guard library.isLiveMode else { return }
            await library.loadBookmarkTags(visibility: visibility, force: true)
            await library.loadBookmarksFeed(visibility: visibility, tag: .some(activeTag), force: true)
        }
    }

    private func bookmarkFilterChip(
        title: String,
        isSelected: Bool,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        ShizukuGlassPill(
            title: title,
            isSelected: isSelected,
            compact: true,
            action: action
        )
        .accessibilityIdentifier(id)
    }

    private func activityEmptyState(for scope: FollowingFeedScope) -> some View {
        ContentUnavailableView {
            Label("尚未关注画师", systemImage: "person.2")
        } description: {
            Text(
                scope == .all
                    ? "在作品详情或画师主页中关注画师，就能在这里看到他们的作品。"
                    : "当前「\(scope.title)」筛选下暂无作品。"
            )
        } actions: {
            Button("去发现", action: discover).buttonStyle(.glass)
        }
    }

    private func bookmarkEmptyState(for visibility: PixivVisibility, tag: String?) -> some View {
        ContentUnavailableView {
            Label(
                tag == nil ? "暂无\(visibility.title)收藏" : "该标签下暂无收藏",
                systemImage: visibility == .private ? "lock.heart" : "heart"
            )
        } description: {
            Text(
                tag != nil
                    ? "切换其他标签或清除筛选查看全部收藏。"
                    : (library.isLiveMode
                       ? "轻点作品上的爱心或在详情页编辑收藏标签与可见性，即可同步到 Pixiv。"
                       : "轻点作品上的爱心或在详情页编辑收藏标签与可见性，即可保存在本机。")
            )
        } actions: {
            if tag != nil {
                Button("查看全部") { selectedBookmarkTag = nil }.buttonStyle(.glass)
            } else {
                Button("去发现", action: discover).buttonStyle(.glass)
            }
        }
    }
}
