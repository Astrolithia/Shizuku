import Foundation
import os
import Testing
@testable import Shizuku

@Suite("加载、缓存、并发顺序与分页失败恢复")
struct LoadingAndRecoveryTests {
    @MainActor
    private static func makeSignedInAuth(userID: String = "2026") async -> AuthSession {
        let account = PixivAccount(
            id: userID,
            name: "Tester",
            account: "tester",
            mailAddress: nil,
            isPremium: false,
            profileImageURLs: .init(small: nil, medium: nil, large: nil)
        )
        let store = InMemoryCredentialStore(
            initial: StoredCredentials(
                accessToken: "acc",
                refreshToken: "ref",
                expirationDate: .now.addingTimeInterval(3600),
                user: account
            )
        )
        let auth = AuthSession(credentialStore: store)
        await auth.restore()
        return auth
    }

    private static func makeWork(id: Int, title: String? = nil) -> Artwork {
        Artwork(
            id: id,
            media: .remote(
                preview: URL(string: "https://i.pximg.net/p/\(id).jpg")!,
                full: URL(string: "https://i.pximg.net/o/\(id).jpg")!
            ),
            title: title ?? "作品 \(id)",
            artist: "画师 \(id)",
            artistID: id * 10,
            date: "2026-07-27",
            tags: ["原创"]
        )
    }

    @Test("冷启动优先展示已有缓存，并在后台静默更新；离线刷新失败保留内容并支持重试")
    @MainActor
    func cacheFirstHydrationAndRefreshErrorRecovery() async throws {
        let cacheDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("shizuku-cache-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: cacheDir) }

        let diskCache = DiskFeedSnapshotCache(baseDirectory: cacheDir)
        let cachedDiscover = [Self.makeWork(id: 101, title: "缓存推荐")]
        let cachedRanking = [Self.makeWork(id: 201, title: "缓存榜首")]
        diskCache.save(
            CachedFeedSnapshot(works: cachedDiscover, nextURL: nil, savedAt: .now),
            namespace: "2026",
            key: "discover_\(DiscoverFeedKind.recommended.rawValue)"
        )
        diskCache.save(
            CachedFeedSnapshot(works: cachedRanking, nextURL: nil, savedAt: .now),
            namespace: "2026",
            key: "ranking_\(RankingPeriod.day.apiMode)_latest"
        )

        let auth = await Self.makeSignedInAuth(userID: "2026")
        let stub = ControlledFeedPixivService()
        let gate = AsyncGate()
        stub.onRecommended = { _ in
            await gate.wait()
            return FeedPage(works: [Self.makeWork(id: 102, title: "最新推荐")], nextURL: nil)
        }
        stub.onRanking = { _, _ in
            FeedPage(works: [Self.makeWork(id: 202, title: "最新榜首")], nextURL: nil)
        }

        let defaults = UserDefaults(suiteName: "Shizuku.LoadTests.\(UUID().uuidString)")!
        let library = Library(
            catalog: SampleCatalog(),
            auth: auth,
            api: stub,
            defaults: defaults,
            feedCache: diskCache
        )

        // 1. 启动后台刷新：在网络未返回前即刻展示磁盘缓存
        let task = Task { await library.loadDiscover(.recommended) }
        try await Task.sleep(for: .milliseconds(30))
        #expect(library.discoverWorks[.recommended]?.map(\.id) == [101])
        #expect(library.discoverLoading.contains(.recommended))

        // 2. 网络返回后更新内容并关闭加载态
        await gate.open()
        await task.value
        #expect(library.discoverWorks[.recommended]?.map(\.id) == [102])
        #expect(!library.discoverLoading.contains(.recommended))

        // 3. 排行榜冷启动同样先读缓存再刷新
        await library.loadRanking(.day)
        #expect(library.rankingWorks(for: .day).map(\.id) == [202])

        // 4. 模拟离线刷新失败：保留已有内容、记录错误、无永久等待
        stub.onRecommended = { _ in
            throw PixivAPIError.server(statusCode: 503, message: "网络不可用")
        }
        await library.loadDiscover(.recommended, force: true)
        #expect(library.discoverWorks[.recommended]?.map(\.id) == [102])
        #expect(library.discoverError[.recommended] != nil)
        #expect(!library.discoverLoading.contains(.recommended))

        // 5. 网络恢复后重试：清除错误并刷新数据
        stub.onRecommended = { _ in
            FeedPage(works: [Self.makeWork(id: 103, title: "恢复后推荐")], nextURL: nil)
        }
        await library.loadDiscover(.recommended, force: true)
        #expect(library.discoverError[.recommended] == nil)
        #expect(library.discoverWorks[.recommended]?.map(\.id) == [103])
    }

    @Test("切榜、切动态范围并发乱序返回时无串榜且不丢失切换请求")
    @MainActor
    func concurrentSwitchingDoesNotCrossContaminate() async throws {
        let auth = await Self.makeSignedInAuth()
        let stub = ControlledFeedPixivService()
        let dayGate = AsyncGate()
        let allScopeGate = AsyncGate()

        stub.onRanking = { period, _ in
            switch period {
            case .day:
                await dayGate.wait()
                return FeedPage(works: [Self.makeWork(id: 1001, title: "日榜1")], nextURL: nil)
            case .week:
                return FeedPage(works: [Self.makeWork(id: 2001, title: "周榜1")], nextURL: nil)
            default:
                return .empty
            }
        }
        stub.onFollowing = { scope in
            switch scope {
            case .all:
                await allScopeGate.wait()
                return FeedPage(works: [Self.makeWork(id: 3001, title: "全部动态")], nextURL: nil)
            case .public:
                return FeedPage(works: [Self.makeWork(id: 3002, title: "公开动态")], nextURL: nil)
            case .private:
                return .empty
            }
        }

        let defaults = UserDefaults(suiteName: "Shizuku.SwitchTests.\(UUID().uuidString)")!
        let library = Library(catalog: SampleCatalog(), auth: auth, api: stub, defaults: defaults)

        // 先发起慢日榜，再切换快周榜
        let dayTask = Task { await library.loadRanking(.day) }
        try await Task.sleep(for: .milliseconds(20))
        await library.loadRanking(.week)

        #expect(library.rankingWorks(for: .week).map(\.id) == [2001])
        #expect(library.rankingWorks(for: .day).isEmpty)

        await dayGate.open()
        await dayTask.value
        #expect(library.rankingWorks(for: .day).map(\.id) == [1001])
        #expect(library.rankingWorks(for: .week).map(\.id) == [2001])
        #expect(!library.isRankingLoading(for: .day))
        #expect(!library.isRankingLoading(for: .week))

        // 先发起慢「全部」动态，再立即切换到「公开」动态（不得被 loading 守卫吞掉）
        let allTask = Task { await library.loadFollowingFeed(scope: .all) }
        try await Task.sleep(for: .milliseconds(20))
        await library.loadFollowingFeed(scope: .public)
        #expect(library.followingWorks(for: .public).map(\.id) == [3002])

        await allScopeGate.open()
        await allTask.value
        #expect(library.followingWorks(for: .all).map(\.id) == [3001])
        #expect(library.followingWorks(for: .public).map(\.id) == [3002])
        #expect(!library.isFollowingLoading(for: .all))
        #expect(!library.isFollowingLoading(for: .public))
    }

    @Test("分页失败保留游标支持重试、去重防重复页，且被刷新覆盖的旧分页响应被丢弃")
    @MainActor
    func pagingFailureRetryDeduplicationAndRefreshSupersede() async throws {
        let auth = await Self.makeSignedInAuth()
        let stub = ControlledFeedPixivService()
        let page2URL = URL(string: "https://app-api.pixiv.net/v1/illust/ranking?offset=30")!

        stub.onRanking = { _, _ in
            FeedPage(works: [Self.makeWork(id: 1), Self.makeWork(id: 2)], nextURL: page2URL)
        }
        stub.onNextPage = { _ in
            throw PixivAPIError.server(statusCode: 500, message: "分页请求超时")
        }

        let defaults = UserDefaults(suiteName: "Shizuku.PagingTests.\(UUID().uuidString)")!
        let library = Library(catalog: SampleCatalog(), auth: auth, api: stub, defaults: defaults)

        await library.loadRanking(.day)
        #expect(library.rankingWorks(for: .day).map(\.id) == [1, 2])

        // 1. 分页失败：记录局部 pagingError，不弹窗污染 actionError，不丢已有数据和 nextURL
        await library.loadMoreRanking(.day)
        #expect(library.rankingPagingError(for: .day) != nil)
        #expect(library.actionError == nil)
        #expect(!library.isRankingPaging(for: .day))
        #expect(library.rankingWorks(for: .day).map(\.id) == [1, 2])

        // 2. 重试分页成功：去除重复项 2，且服务端返回相同 nextURL 时自动终止防循环
        stub.onNextPage = { url in
            FeedPage(works: [Self.makeWork(id: 2), Self.makeWork(id: 3), Self.makeWork(id: 4)], nextURL: url)
        }
        await library.loadMoreRanking(.day)
        #expect(library.rankingPagingError(for: .day) == nil)
        #expect(library.rankingWorks(for: .day).map(\.id) == [1, 2, 3, 4])
        #expect(library.rankingNextURLByKey[RankingQueryKey(period: .day)] == nil)

        // 3. 分页在途期间触发强制刷新：旧分页返回必须被丢弃，不能污染新列表
        let stalePageGate = AsyncGate()
        stub.onDiscover = { _ in
            FeedPage(works: [Self.makeWork(id: 50), Self.makeWork(id: 51)], nextURL: page2URL)
        }
        await library.loadDiscover(.recommended)
        stub.onNextPage = { _ in
            await stalePageGate.wait()
            return FeedPage(works: [Self.makeWork(id: 999)], nextURL: nil)
        }
        let stalePagingTask = Task { await library.loadMoreDiscover(.recommended) }
        try await Task.sleep(for: .milliseconds(20))

        stub.onDiscover = { _ in
            FeedPage(works: [Self.makeWork(id: 60), Self.makeWork(id: 61)], nextURL: nil)
        }
        await library.loadDiscover(.recommended, force: true)
        await stalePageGate.open()
        await stalePagingTask.value

        #expect(library.discoverWorks[.recommended]?.map(\.id) == [60, 61])
        #expect(!library.discoverPaging.contains(.recommended))
    }

    @Test("登出清理缓存后在途请求响应不会回写，且取消请求不会造成永久等待")
    @MainActor
    func signOutAndCancellationLeaveCleanState() async throws {
        let auth = await Self.makeSignedInAuth()
        let stub = ControlledFeedPixivService()
        let gate = AsyncGate()

        stub.onDiscover = { _ in
            await gate.wait()
            return FeedPage(works: [Self.makeWork(id: 777)], nextURL: nil)
        }

        let defaults = UserDefaults(suiteName: "Shizuku.CancelTests.\(UUID().uuidString)")!
        let library = Library(catalog: SampleCatalog(), auth: auth, api: stub, defaults: defaults)

        let inFlight = Task { await library.loadDiscover(.recommended) }
        try await Task.sleep(for: .milliseconds(20))
        #expect(library.discoverLoading.contains(.recommended))

        auth.signOut()
        library.clearLiveCaches()
        await gate.open()
        await inFlight.value

        #expect(library.discoverWorks.isEmpty)
        #expect(library.discoverLoading.isEmpty)
    }
}

private actor AsyncGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func open() {
        isOpen = true
        let pending = waiters
        waiters.removeAll()
        for waiter in pending {
            waiter.resume()
        }
    }
}

private final class ControlledFeedPixivService: PixivServiceProtocol, @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock()
    private var _onRecommended: (@Sendable (DiscoverFeedKind) async throws -> FeedPage)?
    private var _onRanking: (@Sendable (RankingPeriod, String?) async throws -> FeedPage)?
    private var _onFollowing: (@Sendable (FollowingFeedScope) async throws -> FeedPage)?
    private var _onNextPage: (@Sendable (URL) async throws -> FeedPage)?

    var onRecommended: (@Sendable (DiscoverFeedKind) async throws -> FeedPage)? {
        get { lock.withLock { _onRecommended } }
        set { lock.withLock { _onRecommended = newValue } }
    }
    var onDiscover: (@Sendable (DiscoverFeedKind) async throws -> FeedPage)? {
        get { onRecommended }
        set { onRecommended = newValue }
    }
    var onRanking: (@Sendable (RankingPeriod, String?) async throws -> FeedPage)? {
        get { lock.withLock { _onRanking } }
        set { lock.withLock { _onRanking = newValue } }
    }
    var onFollowing: (@Sendable (FollowingFeedScope) async throws -> FeedPage)? {
        get { lock.withLock { _onFollowing } }
        set { lock.withLock { _onFollowing = newValue } }
    }
    var onNextPage: (@Sendable (URL) async throws -> FeedPage)? {
        get { lock.withLock { _onNextPage } }
        set { lock.withLock { _onNextPage = newValue } }
    }

    func recommended(kind: DiscoverFeedKind) async throws -> FeedPage {
        if let handler = onRecommended { return try await handler(kind) }
        return .empty
    }

    func ranking(period: RankingPeriod, date: String?) async throws -> FeedPage {
        if let handler = onRanking { return try await handler(period, date) }
        return .empty
    }

    func followingFeed(scope: FollowingFeedScope) async throws -> FeedPage {
        if let handler = onFollowing { return try await handler(scope) }
        return .empty
    }

    func nextPage(url: URL) async throws -> FeedPage {
        if let handler = onNextPage { return try await handler(url) }
        return .empty
    }

    func bookmarks(userID: Int, visibility: PixivVisibility, tag: String?) async throws -> FeedPage { .empty }
    func bookmarkDetail(illustID: Int) async throws -> BookmarkDetailInfo {
        BookmarkDetailInfo(isBookmarked: false, visibility: .public, tags: [])
    }
    func bookmarkTags(userID: Int, visibility: PixivVisibility) async throws -> BookmarkTagPage { .empty }
    func nextBookmarkTagsPage(url: URL) async throws -> BookmarkTagPage { .empty }
    func related(to illustID: Int) async throws -> FeedPage { .empty }
    func search(query: String, options: PixivSearchOptions) async throws -> FeedPage { .empty }
    func searchPopularPreview(query: String, options: PixivSearchOptions) async throws -> FeedPage { .empty }
    func searchAutocomplete(query: String) async throws -> [SearchSuggestion] { [] }
    func searchUsers(query: String) async throws -> UserPreviewPage { .empty }
    func illustrationDetail(illustID: Int) async throws -> Artwork {
        Artwork(id: illustID, image: "midsummer", title: "Detail", artist: "A", date: "", tags: [])
    }
    func spotlightArticles(category: String) async throws -> SpotlightPage { .empty }
    func nextSpotlightArticlesPage(url: URL) async throws -> SpotlightPage { .empty }
    func recommendedUsers() async throws -> UserPreviewPage { .empty }
    func illustSeries(seriesID: Int) async throws -> MangaSeriesPage { .empty }
    func nextIllustSeriesPage(url: URL) async throws -> MangaSeriesPage { .empty }
    func mangaWatchlist() async throws -> MangaWatchlistPage { .empty }
    func nextMangaWatchlistPage(url: URL) async throws -> MangaWatchlistPage { .empty }
    func setMangaWatchlist(seriesID: Int, watching: Bool) async throws {}
    func novels(feed: NovelFeedKind, userID: Int?) async throws -> NovelPage { .empty }
    func searchNovels(query: String) async throws -> NovelPage { .empty }
    func novelSeries(seriesID: Int) async throws -> NovelPage { .empty }
    func nextNovelsPage(url: URL) async throws -> NovelPage { .empty }
    func novelDetail(novelID: Int) async throws -> NovelItem {
        NovelItem(
            id: novelID, title: "Novel", caption: "", cover: nil, authorName: "A",
            authorID: 1, authorAvatar: nil, date: "", tags: [], textLength: 100,
            pageCount: 1, totalViews: 0, totalBookmarks: 0, xRestrict: 0, aiType: 0,
            series: nil, initialBookmarked: false
        )
    }
    func novelDocument(novelID: Int) async throws -> NovelDocument { NovelDocument(pages: [[]]) }
    func setNovelBookmark(novelID: Int, bookmarked: Bool) async throws {}
    func trendingTags() async throws -> [TrendingTopic] { [] }
    func ugoiraMetadata(illustID: Int) async throws -> UgoiraMetadata {
        UgoiraMetadata(zipURL: URL(string: "https://i.pximg.net/u/\(illustID).zip")!, frames: [])
    }
    func userDetail(userID: Int) async throws -> ArtistProfile {
        ArtistProfile(
            id: userID, name: "A", account: "a", avatar: nil, background: nil,
            bio: "", region: nil, job: nil, webpage: nil, twitterAccount: nil,
            twitterURL: nil, totalIllusts: 0, totalManga: 0, totalNovels: 0,
            totalFollowUsers: 0, totalPublicBookmarks: 0, isFollowed: false,
            followVisibility: .public
        )
    }
    func userWorks(userID: Int, type: ArtistWorkType) async throws -> FeedPage { .empty }
    func userConnections(userID: Int, kind: UserConnectionKind, visibility: PixivVisibility) async throws -> UserPreviewPage { .empty }
    func nextUserConnectionsPage(url: URL) async throws -> UserPreviewPage { .empty }
    func followDetail(userID: Int) async throws -> FollowDetailInfo {
        FollowDetailInfo(isFollowed: false, visibility: .public)
    }
    func comments(illustID: Int) async throws -> CommentPage { .empty }
    func commentReplies(commentID: Int) async throws -> CommentPage { .empty }
    func nextCommentsPage(url: URL) async throws -> CommentPage { .empty }
    func postComment(illustID: Int, comment: String, parentCommentID: Int?) async throws {}
    func setBookmark(illustID: Int, bookmarked: Bool, visibility: PixivVisibility, tags: [String]) async throws {}
    func setFollow(userID: Int, followed: Bool, visibility: PixivVisibility) async throws {}
}
