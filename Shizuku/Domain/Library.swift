import Foundation
import Observation

struct BookmarkFeedKey: Hashable, Sendable {
    let visibility: PixivVisibility
    let tag: String?

    var cacheKey: String {
        let tagPart = tag.map { "_\($0)" } ?? "_all"
        return "bookmarks_\(visibility.rawValue)\(tagPart)"
    }
}

@MainActor
@Observable
final class Library {
    let catalog: any ArtworkCatalog
    let auth: AuthSession
    private let api: any PixivServiceProtocol
    private let defaults: UserDefaults
    private let feedCache: any FeedSnapshotCaching
    private var cacheEpoch = 0
    private var lastCacheNamespace: String?

    // Local offline preview state (persisted in UserDefaults)
    private(set) var bookmarks: Set<Int>
    private(set) var offlineBookmarkRecords: [Int: OfflineBookmarkRecord]
    private(set) var following: Set<String>
    private(set) var offlineFollowVisibility: [String: PixivVisibility]
    private(set) var offlineWatchedSeriesIDs: Set<Int>
    private(set) var offlineNovelBookmarks: Set<Int>
    private(set) var recent: [String]
    private var offlineCommentsByWork: [Int: [ArtworkComment]] = [:]
    private var offlineRepliesByComment: [Int: [ArtworkComment]] = [:]
    private var nextOfflineCommentID = 9000

    // Live authenticated Pixiv state
    private(set) var discoverWorks: [DiscoverFeedKind: [Artwork]] = [:]
    private(set) var discoverNextURL: [DiscoverFeedKind: URL] = [:]
    private(set) var discoverLoading: Set<DiscoverFeedKind> = []
    private(set) var discoverPaging: Set<DiscoverFeedKind> = []
    private(set) var discoverError: [DiscoverFeedKind: String] = [:]
    private(set) var discoverPagingError: [DiscoverFeedKind: String] = [:]
    private var discoverFreshKinds: Set<DiscoverFeedKind> = []
    private var discoverGeneration: [DiscoverFeedKind: Int] = [:]
    private var discoverPagingGeneration: [DiscoverFeedKind: Int] = [:]

    private(set) var rankingWorks: [RankingPeriod: [Artwork]] = [:]
    private(set) var rankingWorksByKey: [RankingQueryKey: [Artwork]] = [:]
    private(set) var rankingNextURLByKey: [RankingQueryKey: URL] = [:]
    private(set) var rankingLoadingKeys: Set<RankingQueryKey> = []
    private(set) var rankingPagingKeys: Set<RankingQueryKey> = []
    private(set) var rankingErrorByKey: [RankingQueryKey: String] = [:]
    private(set) var rankingPagingErrorByKey: [RankingQueryKey: String] = [:]
    private var rankingFreshKeys: Set<RankingQueryKey> = []
    private var rankingGeneration: [RankingQueryKey: Int] = [:]
    private var rankingPagingGeneration: [RankingQueryKey: Int] = [:]

    private(set) var followingScope: FollowingFeedScope = .all
    private(set) var followingFeedByScope: [FollowingFeedScope: [Artwork]] = [:]
    private(set) var followingNextURLByScope: [FollowingFeedScope: URL] = [:]
    private(set) var followingLoadingScopes: Set<FollowingFeedScope> = []
    private(set) var followingPagingScopes: Set<FollowingFeedScope> = []
    private(set) var followingErrorByScope: [FollowingFeedScope: String] = [:]
    private(set) var followingPagingErrorByScope: [FollowingFeedScope: String] = [:]
    private var followingFreshScopes: Set<FollowingFeedScope> = []
    private var followingGeneration: [FollowingFeedScope: Int] = [:]
    private var followingPagingGeneration: [FollowingFeedScope: Int] = [:]

    var followingFeed: [Artwork] { followingFeedByScope[followingScope] ?? [] }
    var followingNextURL: URL? { followingNextURLByScope[followingScope] }
    var followingLoading: Bool { followingLoadingScopes.contains(followingScope) }
    var followingPaging: Bool { followingPagingScopes.contains(followingScope) }
    var followingError: String? { followingErrorByScope[followingScope] }

    private(set) var bookmarkVisibility: PixivVisibility = .public
    private(set) var selectedBookmarkTag: String?
    private(set) var bookmarksFeedByKey: [BookmarkFeedKey: [Artwork]] = [:]
    private(set) var bookmarksNextURLByKey: [BookmarkFeedKey: URL] = [:]
    private(set) var bookmarksLoadingKeys: Set<BookmarkFeedKey> = []
    private(set) var bookmarksPagingKeys: Set<BookmarkFeedKey> = []
    private(set) var bookmarksErrorByKey: [BookmarkFeedKey: String] = [:]
    private(set) var bookmarksPagingErrorByKey: [BookmarkFeedKey: String] = [:]
    private var bookmarksFreshKeys: Set<BookmarkFeedKey> = []
    private var bookmarksGeneration: [BookmarkFeedKey: Int] = [:]
    private var bookmarksPagingGeneration: [BookmarkFeedKey: Int] = [:]
    private(set) var bookmarkTags: [BookmarkTagCount] = []
    private(set) var bookmarkTagsLoading = false

    private var activeBookmarkKey: BookmarkFeedKey {
        BookmarkFeedKey(visibility: bookmarkVisibility, tag: selectedBookmarkTag)
    }
    var bookmarksFeed: [Artwork] { bookmarksFeedByKey[activeBookmarkKey] ?? [] }
    var bookmarksNextURL: URL? { bookmarksNextURLByKey[activeBookmarkKey] }
    var bookmarksLoading: Bool { bookmarksLoadingKeys.contains(activeBookmarkKey) }
    var bookmarksPaging: Bool { bookmarksPagingKeys.contains(activeBookmarkKey) }
    var bookmarksError: String? { bookmarksErrorByKey[activeBookmarkKey] }

    private(set) var trendingTopics: [TrendingTopic] = []
    private(set) var trendingLoading = false

    private(set) var spotlightArticles: [SpotlightArticle] = []
    private(set) var spotlightNextURL: URL?
    private(set) var spotlightLoading = false
    private(set) var spotlightPaging = false
    private(set) var spotlightError: String?

    private(set) var recommendedUsers: [UserPreviewItem] = []
    private(set) var recommendedUsersNextURL: URL?
    private(set) var recommendedUsersLoading = false
    private(set) var recommendedUsersPaging = false
    private(set) var recommendedUsersError: String?

    private(set) var mangaWatchlist: [MangaWatchlistItem] = []
    private(set) var mangaWatchlistNextURL: URL?
    private(set) var mangaWatchlistLoading = false
    private(set) var mangaWatchlistPaging = false
    private(set) var mangaWatchlistError: String?

    private(set) var novelWorks: [NovelFeedKind: [NovelItem]] = [:]
    private(set) var novelNextURL: [NovelFeedKind: URL] = [:]
    private(set) var novelLoading: Set<NovelFeedKind> = []
    private(set) var novelPaging: Set<NovelFeedKind> = []
    private(set) var novelError: [NovelFeedKind: String] = [:]

    private(set) var liveBookmarks: Set<Int> = []
    private(set) var liveNovelBookmarks: Set<Int> = []
    private(set) var liveFollowingArtistIDs: Set<Int> = []
    private(set) var liveFollowVisibilityByUserID: [Int: PixivVisibility] = [:]
    var actionError: String?

    init(
        catalog: any ArtworkCatalog,
        auth: AuthSession,
        api: any PixivServiceProtocol,
        defaults: UserDefaults = .standard,
        feedCache: any FeedSnapshotCaching = InMemoryFeedSnapshotCache()
    ) {
        self.catalog = catalog
        self.auth = auth
        self.api = api
        self.defaults = defaults
        self.feedCache = feedCache

        let savedBookmarks = Set(defaults.array(forKey: "demo.bookmarks") as? [Int] ?? [])
        var initialBookmarkRecords: [Int: OfflineBookmarkRecord]
        if let raw = defaults.data(forKey: "demo.bookmarkRecords"),
           let decoded = try? JSONDecoder().decode([Int: OfflineBookmarkRecord].self, from: raw) {
            initialBookmarkRecords = decoded
        } else {
            initialBookmarkRecords = Dictionary(
                uniqueKeysWithValues: savedBookmarks.map { ($0, OfflineBookmarkRecord(visibility: .public, tags: [])) }
            )
        }
        for id in savedBookmarks where initialBookmarkRecords[id] == nil {
            initialBookmarkRecords[id] = OfflineBookmarkRecord(visibility: .public, tags: [])
        }
        bookmarks = savedBookmarks
        offlineBookmarkRecords = initialBookmarkRecords

        let savedFollowing = Set(defaults.stringArray(forKey: "demo.following") ?? [])
        var initialFollowVisibility: [String: PixivVisibility]
        if let raw = defaults.data(forKey: "demo.followVisibility"),
           let decoded = try? JSONDecoder().decode([String: PixivVisibility].self, from: raw) {
            initialFollowVisibility = decoded
        } else {
            initialFollowVisibility = Dictionary(uniqueKeysWithValues: savedFollowing.map { ($0, .public) })
        }
        for artist in savedFollowing where initialFollowVisibility[artist] == nil {
            initialFollowVisibility[artist] = .public
        }
        following = savedFollowing
        offlineFollowVisibility = initialFollowVisibility
        offlineWatchedSeriesIDs = Set(defaults.array(forKey: "demo.mangaWatchlist") as? [Int] ?? [7001])
        offlineNovelBookmarks = Set(defaults.array(forKey: "demo.novelBookmarks") as? [Int] ?? [])

        recent = defaults.stringArray(forKey: "demo.recent") ?? []
        seedOfflineComments()
    }

    var isLiveMode: Bool {
        auth.isSignedIn
    }

    func isBookmarked(_ work: Artwork) -> Bool {
        isLiveMode ? liveBookmarks.contains(work.id) : bookmarks.contains(work.id)
    }

    func isFollowing(_ work: Artwork) -> Bool {
        isFollowing(userID: work.artistID, artistName: work.artist)
    }

    func isFollowing(userID: Int?, artistName: String) -> Bool {
        if isLiveMode, let userID {
            return liveFollowingArtistIDs.contains(userID)
        }
        return following.contains(artistName)
    }

    func followVisibility(userID: Int?, artistName: String) -> PixivVisibility {
        if isLiveMode, let userID {
            return liveFollowVisibilityByUserID[userID] ?? .public
        }
        return offlineFollowVisibility[artistName] ?? .public
    }

    func toggleBookmark(_ work: Artwork) {
        if isLiveMode {
            let nextState = !liveBookmarks.contains(work.id)
            applyLiveBookmark(work, bookmarked: nextState, visibility: .public)
            Task {
                do {
                    try await api.setBookmark(illustID: work.id, bookmarked: nextState, visibility: .public, tags: [])
                } catch is CancellationError {
                    return
                } catch {
                    applyLiveBookmark(work, bookmarked: !nextState, visibility: .public)
                    actionError = error.localizedDescription
                }
            }
            return
        }

        if bookmarks.contains(work.id) {
            bookmarks.remove(work.id)
            offlineBookmarkRecords.removeValue(forKey: work.id)
        } else {
            bookmarks.insert(work.id)
            offlineBookmarkRecords[work.id] = OfflineBookmarkRecord(visibility: .public, tags: [])
        }
        persistOfflineBookmarks()
    }

    func toggleFollowing(_ work: Artwork) {
        let nextState = !isFollowing(work)
        Task {
            await setFollow(
                userID: work.artistID,
                artistName: work.artist,
                followed: nextState,
                visibility: .public
            )
        }
    }

    func toggleFollowing(_ artist: String) {
        let nextState = !following.contains(artist)
        setOfflineFollow(artistName: artist, followed: nextState, visibility: .public)
    }

    func setFollow(
        userID: Int?,
        artistName: String,
        followed: Bool,
        visibility: PixivVisibility = .public
    ) async {
        if isLiveMode, let userID {
            let previousFollowed = liveFollowingArtistIDs.contains(userID)
            let previousVisibility = liveFollowVisibilityByUserID[userID] ?? .public
            setLiveFollowState(artistID: userID, followed: followed, visibility: visibility)
            do {
                try await api.setFollow(userID: userID, followed: followed, visibility: visibility)
            } catch is CancellationError {
                return
            } catch {
                setLiveFollowState(artistID: userID, followed: previousFollowed, visibility: previousVisibility)
                actionError = error.localizedDescription
            }
            return
        }

        setOfflineFollow(artistName: artistName, followed: followed, visibility: visibility)
    }

    func remember(_ query: String) {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        recent = [term] + recent.filter { $0 != term }.prefix(7)
        defaults.set(recent, forKey: "demo.recent")
    }

    func clearRecent() {
        recent = []
        defaults.removeObject(forKey: "demo.recent")
    }

    private var cacheNamespace: String? {
        guard isLiveMode, let accountID = auth.account?.id, !accountID.isEmpty else { return nil }
        lastCacheNamespace = accountID
        return accountID
    }

    func clearLiveCaches() {
        cacheEpoch += 1
        if !isLiveMode, let previousNamespace = lastCacheNamespace {
            feedCache.clear(namespace: previousNamespace)
            lastCacheNamespace = nil
        }

        discoverWorks = [:]
        discoverNextURL = [:]
        discoverLoading = []
        discoverPaging = []
        discoverError = [:]
        discoverPagingError = [:]
        discoverFreshKinds = []
        discoverGeneration = [:]
        discoverPagingGeneration = [:]

        rankingWorks = [:]
        rankingWorksByKey = [:]
        rankingNextURLByKey = [:]
        rankingLoadingKeys = []
        rankingPagingKeys = []
        rankingErrorByKey = [:]
        rankingPagingErrorByKey = [:]
        rankingFreshKeys = []
        rankingGeneration = [:]
        rankingPagingGeneration = [:]

        followingScope = .all
        followingFeedByScope = [:]
        followingNextURLByScope = [:]
        followingLoadingScopes = []
        followingPagingScopes = []
        followingErrorByScope = [:]
        followingPagingErrorByScope = [:]
        followingFreshScopes = []
        followingGeneration = [:]
        followingPagingGeneration = [:]

        bookmarkVisibility = .public
        selectedBookmarkTag = nil
        bookmarksFeedByKey = [:]
        bookmarksNextURLByKey = [:]
        bookmarksLoadingKeys = []
        bookmarksPagingKeys = []
        bookmarksErrorByKey = [:]
        bookmarksPagingErrorByKey = [:]
        bookmarksFreshKeys = []
        bookmarksGeneration = [:]
        bookmarksPagingGeneration = [:]
        bookmarkTags = []
        bookmarkTagsLoading = false

        trendingTopics = []
        trendingLoading = false
        spotlightArticles = []
        spotlightNextURL = nil
        spotlightLoading = false
        spotlightPaging = false
        spotlightError = nil
        recommendedUsers = []
        recommendedUsersNextURL = nil
        recommendedUsersLoading = false
        recommendedUsersPaging = false
        recommendedUsersError = nil
        mangaWatchlist = []
        mangaWatchlistNextURL = nil
        mangaWatchlistLoading = false
        mangaWatchlistPaging = false
        mangaWatchlistError = nil
        novelWorks = [:]
        novelNextURL = [:]
        novelLoading = []
        novelPaging = []
        novelError = [:]
        liveBookmarks = []
        liveNovelBookmarks = []
        liveFollowingArtistIDs = []
        liveFollowVisibilityByUserID = [:]
        actionError = nil
    }

    // MARK: - Offline Filtered Views

    func offlineFollowingWorks(scope: FollowingFeedScope) -> [Artwork] {
        catalog.works.filter { work in
            guard following.contains(work.artist) else { return false }
            let visibility = offlineFollowVisibility[work.artist] ?? .public
            return switch scope {
            case .all: true
            case .public: visibility == .public
            case .private: visibility == .private
            }
        }
    }

    func offlineBookmarkedWorks(visibility: PixivVisibility, tag: String?) -> [Artwork] {
        catalog.works.filter { work in
            guard bookmarks.contains(work.id) else { return false }
            let record = offlineBookmarkRecords[work.id] ?? OfflineBookmarkRecord(visibility: .public, tags: [])
            guard record.visibility == visibility else { return false }
            if let tag, !tag.isEmpty {
                return record.tags.contains(tag)
            }
            return true
        }
    }

    func offlineBookmarkTags(visibility: PixivVisibility) -> [BookmarkTagCount] {
        var counts: [String: Int] = [:]
        for id in bookmarks {
            let record = offlineBookmarkRecords[id] ?? OfflineBookmarkRecord(visibility: .public, tags: [])
            guard record.visibility == visibility else { continue }
            for tag in record.tags {
                counts[tag, default: 0] += 1
            }
        }
        return counts
            .map { BookmarkTagCount(name: $0.key, count: $0.value) }
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                return lhs.name < rhs.name
            }
    }

    // MARK: - Discover

    func discoverPagingError(for kind: DiscoverFeedKind) -> String? {
        discoverPagingError[kind]
    }

    private func discoverCacheKey(for kind: DiscoverFeedKind) -> String {
        "discover_\(kind.rawValue)"
    }

    private func hydrateDiscoverFromCacheIfNeeded(_ kind: DiscoverFeedKind) {
        guard (discoverWorks[kind] ?? []).isEmpty,
              let namespace = cacheNamespace,
              let cached = feedCache.load(namespace: namespace, key: discoverCacheKey(for: kind)),
              !cached.works.isEmpty
        else { return }
        ingestStatuses(from: cached.works)
        discoverWorks[kind] = deduplicated(cached.works)
        discoverNextURL[kind] = cached.nextURL
    }

    func loadDiscover(_ kind: DiscoverFeedKind, force: Bool = false) async {
        guard isLiveMode else { return }
        hydrateDiscoverFromCacheIfNeeded(kind)

        let hasCached = !(discoverWorks[kind] ?? []).isEmpty
        if !force, hasCached, discoverFreshKinds.contains(kind) { return }
        if !force, discoverLoading.contains(kind) { return }

        let epoch = cacheEpoch
        let nextGen = (discoverGeneration[kind] ?? 0) + 1
        discoverGeneration[kind] = nextGen
        discoverPagingGeneration[kind] = (discoverPagingGeneration[kind] ?? 0) + 1
        discoverPaging.remove(kind)
        discoverLoading.insert(kind)
        discoverError[kind] = nil
        discoverPagingError[kind] = nil
        defer {
            if epoch == cacheEpoch, discoverGeneration[kind] == nextGen {
                discoverLoading.remove(kind)
            }
        }

        do {
            let page = try await api.recommended(kind: kind)
            guard epoch == cacheEpoch, discoverGeneration[kind] == nextGen else { return }
            ingestStatuses(from: page.works)
            let deduped = deduplicated(page.works)
            discoverWorks[kind] = deduped
            discoverNextURL[kind] = page.nextURL
            discoverFreshKinds.insert(kind)
            if let namespace = cacheNamespace {
                feedCache.save(
                    CachedFeedSnapshot(works: deduped, nextURL: page.nextURL, savedAt: .now),
                    namespace: namespace,
                    key: discoverCacheKey(for: kind)
                )
            }
        } catch is CancellationError {
            return
        } catch {
            guard epoch == cacheEpoch, discoverGeneration[kind] == nextGen else { return }
            discoverError[kind] = error.localizedDescription
        }
    }

    func loadMoreDiscover(_ kind: DiscoverFeedKind) async {
        guard isLiveMode,
              let nextURL = discoverNextURL[kind],
              !discoverPaging.contains(kind),
              !discoverLoading.contains(kind)
        else { return }

        let epoch = cacheEpoch
        let feedGen = discoverGeneration[kind] ?? 0
        let pageGen = (discoverPagingGeneration[kind] ?? 0) + 1
        discoverPagingGeneration[kind] = pageGen
        discoverPaging.insert(kind)
        discoverPagingError[kind] = nil
        defer {
            if epoch == cacheEpoch, discoverPagingGeneration[kind] == pageGen {
                discoverPaging.remove(kind)
            }
        }

        do {
            let page = try await api.nextPage(url: nextURL)
            guard epoch == cacheEpoch,
                  (discoverGeneration[kind] ?? 0) == feedGen,
                  discoverPagingGeneration[kind] == pageGen
            else { return }
            ingestStatuses(from: page.works)
            let merged = deduplicated((discoverWorks[kind] ?? []) + page.works)
            discoverWorks[kind] = merged
            let resolvedNextURL = (page.nextURL == nextURL) ? nil : page.nextURL
            discoverNextURL[kind] = resolvedNextURL
            if let namespace = cacheNamespace {
                feedCache.save(
                    CachedFeedSnapshot(works: merged, nextURL: resolvedNextURL, savedAt: .now),
                    namespace: namespace,
                    key: discoverCacheKey(for: kind)
                )
            }
        } catch is CancellationError {
            return
        } catch {
            guard epoch == cacheEpoch,
                  (discoverGeneration[kind] ?? 0) == feedGen,
                  discoverPagingGeneration[kind] == pageGen
            else { return }
            discoverPagingError[kind] = error.localizedDescription
        }
    }

    // MARK: - Spotlight & Recommended Users (M4)

    var offlineSpotlightArticles: [SpotlightArticle] {
        [
            SpotlightArticle(
                id: 9101,
                title: "盛夏海风与蓝色时刻 · 海岸线插画特辑",
                category: "illustration",
                subcategoryLabel: "插画特辑",
                thumbnail: .asset("midsummer"),
                articleURL: URL(string: "https://www.pixivision.net/zh/a/9101")!,
                publishDate: "7 月 27 日",
                summary: "收录以盛夏海岸、电线剪影与蓝调夜空为主题的三幅离线示例插画，支持站内点击直达作品详情与画师主页。",
                sampleWorkIDs: [101, 103, 108]
            ),
            SpotlightArticle(
                id: 9102,
                title: "黄昏街道与灯火余晖 · 城市光影特辑",
                category: "illustration",
                subcategoryLabel: "风景特辑",
                thumbnail: .asset("ember"),
                articleURL: URL(string: "https://www.pixivision.net/zh/a/9102")!,
                publishDate: "7 月 26 日",
                summary: "精选放学后橘红色街道、薄明与灯火光影作品，展示黄昏时分的温暖氛围。",
                sampleWorkIDs: [102, 107, 110]
            ),
            SpotlightArticle(
                id: 9103,
                title: "樱花与花田的季节来信 · 春夏植物特辑",
                category: "illustration",
                subcategoryLabel: "主题特辑",
                thumbnail: .asset("bloom"),
                articleURL: URL(string: "https://www.pixivision.net/zh/a/9103")!,
                publishDate: "7 月 24 日",
                summary: "从樱花飘落到风吹花田，收集轻盈通透的自然色彩练习。",
                sampleWorkIDs: [104, 105, 109, 111]
            )
        ]
    }

    var displayedSpotlightArticles: [SpotlightArticle] {
        isLiveMode ? spotlightArticles : offlineSpotlightArticles
    }

    var offlineRecommendedUsers: [UserPreviewItem] {
        catalogArtistNames().enumerated().map { idx, name in
            let works = catalog.works.filter { $0.artist == name }
            return UserPreviewItem(
                id: 7500 + idx,
                name: name,
                account: name.lowercased(),
                avatar: works.first?.avatar ?? works.first?.media,
                isFollowed: following.contains(name),
                works: Array(works.prefix(3))
            )
        }
    }

    var displayedRecommendedUsers: [UserPreviewItem] {
        isLiveMode ? recommendedUsers : offlineRecommendedUsers
    }

    var discoverTagTopics: [TrendingTopic] {
        if isLiveMode, !trendingTopics.isEmpty {
            return Array(trendingTopics.prefix(12))
        }
        let defaults = ["夏天", "海边", "星空", "蓝天", "黄昏", "樱花", "花田", "街道"]
        return defaults.compactMap { tag in
            guard let work = catalog.works.first(where: { $0.tags.contains(tag) }) else { return nil }
            return TrendingTopic(tag: tag, displayName: tag, media: work.media)
        }
    }

    func loadSpotlightArticles(force: Bool = false) async {
        guard isLiveMode else { return }
        if !force, !spotlightArticles.isEmpty { return }
        guard !spotlightLoading else { return }

        spotlightLoading = true
        spotlightError = nil
        defer { spotlightLoading = false }

        do {
            let page = try await api.spotlightArticles(category: "all")
            var seen: Set<Int> = []
            spotlightArticles = page.articles.filter { seen.insert($0.id).inserted }
            spotlightNextURL = page.nextURL
        } catch is CancellationError {
            return
        } catch {
            spotlightError = error.localizedDescription
        }
    }

    func loadMoreSpotlightArticles() async {
        guard isLiveMode, let nextURL = spotlightNextURL, !spotlightPaging, !spotlightLoading else { return }
        spotlightPaging = true
        defer { spotlightPaging = false }

        do {
            let page = try await api.nextSpotlightArticlesPage(url: nextURL)
            var seen = Set(spotlightArticles.map(\.id))
            spotlightArticles.append(contentsOf: page.articles.filter { seen.insert($0.id).inserted })
            spotlightNextURL = page.nextURL
        } catch is CancellationError {
            return
        } catch {
            actionError = error.localizedDescription
        }
    }

    func loadRecommendedUsers(force: Bool = false) async {
        guard isLiveMode else { return }
        if !force, !recommendedUsers.isEmpty { return }
        guard !recommendedUsersLoading else { return }

        recommendedUsersLoading = true
        recommendedUsersError = nil
        defer { recommendedUsersLoading = false }

        do {
            let page = try await api.recommendedUsers()
            for item in page.users where item.isFollowed {
                liveFollowingArtistIDs.insert(item.id)
            }
            var seen: Set<Int> = []
            recommendedUsers = page.users.filter { seen.insert($0.id).inserted }
            recommendedUsersNextURL = page.nextURL
        } catch is CancellationError {
            return
        } catch {
            recommendedUsersError = error.localizedDescription
        }
    }

    func loadMoreRecommendedUsers() async {
        guard isLiveMode, let nextURL = recommendedUsersNextURL, !recommendedUsersPaging, !recommendedUsersLoading else { return }
        recommendedUsersPaging = true
        defer { recommendedUsersPaging = false }

        do {
            let page = try await api.nextUserConnectionsPage(url: nextURL)
            for item in page.users where item.isFollowed {
                liveFollowingArtistIDs.insert(item.id)
            }
            var seen = Set(recommendedUsers.map(\.id))
            recommendedUsers.append(contentsOf: page.users.filter { seen.insert($0.id).inserted })
            recommendedUsersNextURL = page.nextURL
        } catch is CancellationError {
            return
        } catch {
            actionError = error.localizedDescription
        }
    }

    // MARK: - Ranking

    func rankingWorks(for period: RankingPeriod, date: Date? = nil) -> [Artwork] {
        let key = RankingQueryKey(period: period, date: date)
        return rankingWorksByKey[key] ?? []
    }

    func isRankingLoading(for period: RankingPeriod, date: Date? = nil) -> Bool {
        rankingLoadingKeys.contains(RankingQueryKey(period: period, date: date))
    }

    func isRankingPaging(for period: RankingPeriod, date: Date? = nil) -> Bool {
        rankingPagingKeys.contains(RankingQueryKey(period: period, date: date))
    }

    func rankingError(for period: RankingPeriod, date: Date? = nil) -> String? {
        rankingErrorByKey[RankingQueryKey(period: period, date: date)]
    }

    func rankingPagingError(for period: RankingPeriod, date: Date? = nil) -> String? {
        rankingPagingErrorByKey[RankingQueryKey(period: period, date: date)]
    }

    private func rankingCacheKey(for key: RankingQueryKey) -> String {
        "ranking_\(key.period.apiMode)_\(key.dateKey ?? "latest")"
    }

    private func hydrateRankingFromCacheIfNeeded(_ key: RankingQueryKey) {
        guard (rankingWorksByKey[key] ?? []).isEmpty,
              let namespace = cacheNamespace,
              let cached = feedCache.load(namespace: namespace, key: rankingCacheKey(for: key)),
              !cached.works.isEmpty
        else { return }
        ingestStatuses(from: cached.works)
        let deduped = deduplicated(cached.works)
        rankingWorksByKey[key] = deduped
        if key.dateKey == nil {
            rankingWorks[key.period] = deduped
        }
        rankingNextURLByKey[key] = cached.nextURL
    }

    func loadRanking(_ period: RankingPeriod, date: Date? = nil, force: Bool = false) async {
        guard isLiveMode else { return }
        let key = RankingQueryKey(period: period, date: date)
        hydrateRankingFromCacheIfNeeded(key)

        let hasCached = !(rankingWorksByKey[key] ?? []).isEmpty
        if !force, hasCached, rankingFreshKeys.contains(key) { return }
        if !force, rankingLoadingKeys.contains(key) { return }

        let epoch = cacheEpoch
        let nextGen = (rankingGeneration[key] ?? 0) + 1
        rankingGeneration[key] = nextGen
        rankingPagingGeneration[key] = (rankingPagingGeneration[key] ?? 0) + 1
        rankingPagingKeys.remove(key)
        rankingLoadingKeys.insert(key)
        rankingErrorByKey[key] = nil
        rankingPagingErrorByKey[key] = nil
        defer {
            if epoch == cacheEpoch, rankingGeneration[key] == nextGen {
                rankingLoadingKeys.remove(key)
            }
        }

        do {
            let page = try await api.ranking(period: period, date: key.dateKey)
            guard epoch == cacheEpoch, rankingGeneration[key] == nextGen else { return }
            ingestStatuses(from: page.works)
            let deduped = deduplicated(page.works)
            rankingWorksByKey[key] = deduped
            if key.dateKey == nil {
                rankingWorks[period] = deduped
            }
            rankingNextURLByKey[key] = page.nextURL
            rankingFreshKeys.insert(key)
            if let namespace = cacheNamespace {
                feedCache.save(
                    CachedFeedSnapshot(works: deduped, nextURL: page.nextURL, savedAt: .now),
                    namespace: namespace,
                    key: rankingCacheKey(for: key)
                )
            }
        } catch is CancellationError {
            return
        } catch {
            guard epoch == cacheEpoch, rankingGeneration[key] == nextGen else { return }
            rankingErrorByKey[key] = error.localizedDescription
        }
    }

    func loadMoreRanking(_ period: RankingPeriod, date: Date? = nil) async {
        let key = RankingQueryKey(period: period, date: date)
        guard isLiveMode,
              let nextURL = rankingNextURLByKey[key],
              !rankingPagingKeys.contains(key),
              !rankingLoadingKeys.contains(key)
        else { return }

        let epoch = cacheEpoch
        let feedGen = rankingGeneration[key] ?? 0
        let pageGen = (rankingPagingGeneration[key] ?? 0) + 1
        rankingPagingGeneration[key] = pageGen
        rankingPagingKeys.insert(key)
        rankingPagingErrorByKey[key] = nil
        defer {
            if epoch == cacheEpoch, rankingPagingGeneration[key] == pageGen {
                rankingPagingKeys.remove(key)
            }
        }

        do {
            let page = try await api.nextPage(url: nextURL)
            guard epoch == cacheEpoch,
                  (rankingGeneration[key] ?? 0) == feedGen,
                  rankingPagingGeneration[key] == pageGen
            else { return }
            ingestStatuses(from: page.works)
            let merged = deduplicated((rankingWorksByKey[key] ?? []) + page.works)
            rankingWorksByKey[key] = merged
            if key.dateKey == nil {
                rankingWorks[period] = merged
            }
            let resolvedNextURL = (page.nextURL == nextURL) ? nil : page.nextURL
            rankingNextURLByKey[key] = resolvedNextURL
            if let namespace = cacheNamespace {
                feedCache.save(
                    CachedFeedSnapshot(works: merged, nextURL: resolvedNextURL, savedAt: .now),
                    namespace: namespace,
                    key: rankingCacheKey(for: key)
                )
            }
        } catch is CancellationError {
            return
        } catch {
            guard epoch == cacheEpoch,
                  (rankingGeneration[key] ?? 0) == feedGen,
                  rankingPagingGeneration[key] == pageGen
            else { return }
            rankingPagingErrorByKey[key] = error.localizedDescription
        }
    }

    // MARK: - Following & Bookmarks

    func followingWorks(for scope: FollowingFeedScope) -> [Artwork] {
        followingFeedByScope[scope] ?? []
    }

    func isFollowingLoading(for scope: FollowingFeedScope) -> Bool {
        followingLoadingScopes.contains(scope)
    }

    func isFollowingPaging(for scope: FollowingFeedScope) -> Bool {
        followingPagingScopes.contains(scope)
    }

    func followingError(for scope: FollowingFeedScope) -> String? {
        followingErrorByScope[scope]
    }

    func followingPagingError(for scope: FollowingFeedScope) -> String? {
        followingPagingErrorByScope[scope]
    }

    private func followingCacheKey(for scope: FollowingFeedScope) -> String {
        "following_\(scope.rawValue)"
    }

    private func hydrateFollowingFromCacheIfNeeded(_ scope: FollowingFeedScope) {
        guard (followingFeedByScope[scope] ?? []).isEmpty,
              let namespace = cacheNamespace,
              let cached = feedCache.load(namespace: namespace, key: followingCacheKey(for: scope)),
              !cached.works.isEmpty
        else { return }
        ingestStatuses(from: cached.works)
        followingFeedByScope[scope] = deduplicated(cached.works)
        followingNextURLByScope[scope] = cached.nextURL
    }

    func loadFollowingFeed(scope: FollowingFeedScope? = nil, force: Bool = false) async {
        let targetScope = scope ?? followingScope
        followingScope = targetScope

        guard isLiveMode else { return }
        hydrateFollowingFromCacheIfNeeded(targetScope)

        let hasCached = !(followingFeedByScope[targetScope] ?? []).isEmpty
        if !force, hasCached, followingFreshScopes.contains(targetScope) { return }
        if !force, followingLoadingScopes.contains(targetScope) { return }

        let epoch = cacheEpoch
        let nextGen = (followingGeneration[targetScope] ?? 0) + 1
        followingGeneration[targetScope] = nextGen
        followingPagingGeneration[targetScope] = (followingPagingGeneration[targetScope] ?? 0) + 1
        followingPagingScopes.remove(targetScope)
        followingLoadingScopes.insert(targetScope)
        followingErrorByScope[targetScope] = nil
        followingPagingErrorByScope[targetScope] = nil
        defer {
            if epoch == cacheEpoch, followingGeneration[targetScope] == nextGen {
                followingLoadingScopes.remove(targetScope)
            }
        }

        do {
            let page = try await api.followingFeed(scope: targetScope)
            guard epoch == cacheEpoch, followingGeneration[targetScope] == nextGen else { return }
            ingestStatuses(from: page.works)
            let deduped = deduplicated(page.works)
            followingFeedByScope[targetScope] = deduped
            followingNextURLByScope[targetScope] = page.nextURL
            followingFreshScopes.insert(targetScope)
            if let namespace = cacheNamespace {
                feedCache.save(
                    CachedFeedSnapshot(works: deduped, nextURL: page.nextURL, savedAt: .now),
                    namespace: namespace,
                    key: followingCacheKey(for: targetScope)
                )
            }
        } catch is CancellationError {
            return
        } catch {
            guard epoch == cacheEpoch, followingGeneration[targetScope] == nextGen else { return }
            followingErrorByScope[targetScope] = error.localizedDescription
        }
    }

    func loadMoreFollowingFeed(scope: FollowingFeedScope? = nil) async {
        let targetScope = scope ?? followingScope
        guard isLiveMode,
              let nextURL = followingNextURLByScope[targetScope],
              !followingPagingScopes.contains(targetScope),
              !followingLoadingScopes.contains(targetScope)
        else { return }

        let epoch = cacheEpoch
        let feedGen = followingGeneration[targetScope] ?? 0
        let pageGen = (followingPagingGeneration[targetScope] ?? 0) + 1
        followingPagingGeneration[targetScope] = pageGen
        followingPagingScopes.insert(targetScope)
        followingPagingErrorByScope[targetScope] = nil
        defer {
            if epoch == cacheEpoch, followingPagingGeneration[targetScope] == pageGen {
                followingPagingScopes.remove(targetScope)
            }
        }

        do {
            let page = try await api.nextPage(url: nextURL)
            guard epoch == cacheEpoch,
                  (followingGeneration[targetScope] ?? 0) == feedGen,
                  followingPagingGeneration[targetScope] == pageGen
            else { return }
            ingestStatuses(from: page.works)
            let merged = deduplicated((followingFeedByScope[targetScope] ?? []) + page.works)
            followingFeedByScope[targetScope] = merged
            let resolvedNextURL = (page.nextURL == nextURL) ? nil : page.nextURL
            followingNextURLByScope[targetScope] = resolvedNextURL
            if let namespace = cacheNamespace {
                feedCache.save(
                    CachedFeedSnapshot(works: merged, nextURL: resolvedNextURL, savedAt: .now),
                    namespace: namespace,
                    key: followingCacheKey(for: targetScope)
                )
            }
        } catch is CancellationError {
            return
        } catch {
            guard epoch == cacheEpoch,
                  (followingGeneration[targetScope] ?? 0) == feedGen,
                  followingPagingGeneration[targetScope] == pageGen
            else { return }
            followingPagingErrorByScope[targetScope] = error.localizedDescription
        }
    }

    func bookmarksWorks(visibility: PixivVisibility, tag: String?) -> [Artwork] {
        bookmarksFeedByKey[BookmarkFeedKey(visibility: visibility, tag: tag)] ?? []
    }

    func isBookmarksLoading(visibility: PixivVisibility, tag: String?) -> Bool {
        bookmarksLoadingKeys.contains(BookmarkFeedKey(visibility: visibility, tag: tag))
    }

    func isBookmarksPaging(visibility: PixivVisibility, tag: String?) -> Bool {
        bookmarksPagingKeys.contains(BookmarkFeedKey(visibility: visibility, tag: tag))
    }

    func bookmarksError(visibility: PixivVisibility, tag: String?) -> String? {
        bookmarksErrorByKey[BookmarkFeedKey(visibility: visibility, tag: tag)]
    }

    func bookmarksPagingError(visibility: PixivVisibility, tag: String?) -> String? {
        bookmarksPagingErrorByKey[BookmarkFeedKey(visibility: visibility, tag: tag)]
    }

    private func hydrateBookmarksFromCacheIfNeeded(_ key: BookmarkFeedKey) {
        guard (bookmarksFeedByKey[key] ?? []).isEmpty,
              let namespace = cacheNamespace,
              let cached = feedCache.load(namespace: namespace, key: key.cacheKey),
              !cached.works.isEmpty
        else { return }
        ingestStatuses(from: cached.works)
        bookmarksFeedByKey[key] = deduplicated(cached.works)
        bookmarksNextURLByKey[key] = cached.nextURL
    }

    func loadBookmarksFeed(
        visibility: PixivVisibility? = nil,
        tag: String?? = nil,
        force: Bool = false
    ) async {
        let targetVisibility = visibility ?? bookmarkVisibility
        let targetTag: String? = switch tag {
        case .none: selectedBookmarkTag
        case let .some(explicitTag): explicitTag
        }
        bookmarkVisibility = targetVisibility
        selectedBookmarkTag = targetTag

        guard isLiveMode, let userID = auth.userID else { return }
        let key = BookmarkFeedKey(visibility: targetVisibility, tag: targetTag)
        hydrateBookmarksFromCacheIfNeeded(key)

        let hasCached = !(bookmarksFeedByKey[key] ?? []).isEmpty
        if !force, hasCached, bookmarksFreshKeys.contains(key) { return }
        if !force, bookmarksLoadingKeys.contains(key) { return }

        let epoch = cacheEpoch
        let nextGen = (bookmarksGeneration[key] ?? 0) + 1
        bookmarksGeneration[key] = nextGen
        bookmarksPagingGeneration[key] = (bookmarksPagingGeneration[key] ?? 0) + 1
        bookmarksPagingKeys.remove(key)
        bookmarksLoadingKeys.insert(key)
        bookmarksErrorByKey[key] = nil
        bookmarksPagingErrorByKey[key] = nil
        defer {
            if epoch == cacheEpoch, bookmarksGeneration[key] == nextGen {
                bookmarksLoadingKeys.remove(key)
            }
        }

        do {
            let page = try await api.bookmarks(userID: userID, visibility: targetVisibility, tag: targetTag)
            guard epoch == cacheEpoch, bookmarksGeneration[key] == nextGen else { return }
            ingestStatuses(from: page.works)
            let deduped = deduplicated(page.works)
            bookmarksFeedByKey[key] = deduped
            bookmarksNextURLByKey[key] = page.nextURL
            bookmarksFreshKeys.insert(key)
            if let namespace = cacheNamespace {
                feedCache.save(
                    CachedFeedSnapshot(works: deduped, nextURL: page.nextURL, savedAt: .now),
                    namespace: namespace,
                    key: key.cacheKey
                )
            }
        } catch is CancellationError {
            return
        } catch {
            guard epoch == cacheEpoch, bookmarksGeneration[key] == nextGen else { return }
            bookmarksErrorByKey[key] = error.localizedDescription
        }
    }

    func loadMoreBookmarksFeed(visibility: PixivVisibility? = nil, tag: String?? = nil) async {
        let targetVisibility = visibility ?? bookmarkVisibility
        let targetTag: String? = switch tag {
        case .none: selectedBookmarkTag
        case let .some(explicitTag): explicitTag
        }
        let key = BookmarkFeedKey(visibility: targetVisibility, tag: targetTag)
        guard isLiveMode,
              let nextURL = bookmarksNextURLByKey[key],
              !bookmarksPagingKeys.contains(key),
              !bookmarksLoadingKeys.contains(key)
        else { return }

        let epoch = cacheEpoch
        let feedGen = bookmarksGeneration[key] ?? 0
        let pageGen = (bookmarksPagingGeneration[key] ?? 0) + 1
        bookmarksPagingGeneration[key] = pageGen
        bookmarksPagingKeys.insert(key)
        bookmarksPagingErrorByKey[key] = nil
        defer {
            if epoch == cacheEpoch, bookmarksPagingGeneration[key] == pageGen {
                bookmarksPagingKeys.remove(key)
            }
        }

        do {
            let page = try await api.nextPage(url: nextURL)
            guard epoch == cacheEpoch,
                  (bookmarksGeneration[key] ?? 0) == feedGen,
                  bookmarksPagingGeneration[key] == pageGen
            else { return }
            ingestStatuses(from: page.works)
            let merged = deduplicated((bookmarksFeedByKey[key] ?? []) + page.works)
            bookmarksFeedByKey[key] = merged
            let resolvedNextURL = (page.nextURL == nextURL) ? nil : page.nextURL
            bookmarksNextURLByKey[key] = resolvedNextURL
            if let namespace = cacheNamespace {
                feedCache.save(
                    CachedFeedSnapshot(works: merged, nextURL: resolvedNextURL, savedAt: .now),
                    namespace: namespace,
                    key: key.cacheKey
                )
            }
        } catch is CancellationError {
            return
        } catch {
            guard epoch == cacheEpoch,
                  (bookmarksGeneration[key] ?? 0) == feedGen,
                  bookmarksPagingGeneration[key] == pageGen
            else { return }
            bookmarksPagingErrorByKey[key] = error.localizedDescription
        }
    }

    func loadBookmarkTags(visibility: PixivVisibility? = nil, force: Bool = false) async {
        let targetVisibility = visibility ?? bookmarkVisibility
        guard isLiveMode, let userID = auth.userID else { return }
        if !force, !bookmarkTags.isEmpty, targetVisibility == bookmarkVisibility { return }
        guard !bookmarkTagsLoading else { return }

        bookmarkTagsLoading = true
        defer { bookmarkTagsLoading = false }

        do {
            var collected: [BookmarkTagCount] = []
            var page = try await api.bookmarkTags(userID: userID, visibility: targetVisibility)
            collected.append(contentsOf: page.tags)
            var hops = 0
            while let next = page.nextURL, hops < 3 {
                page = try await api.nextBookmarkTagsPage(url: next)
                collected.append(contentsOf: page.tags)
                hops += 1
            }
            var seen: Set<String> = []
            bookmarkTags = collected.filter { seen.insert($0.name).inserted }
        } catch is CancellationError {
            return
        } catch {
            return
        }
    }

    // MARK: - Bookmark Detail & Editing

    func bookmarkDetail(for work: Artwork) async throws -> BookmarkDetailInfo {
        if isLiveMode {
            return try await api.bookmarkDetail(illustID: work.id)
        }

        let isSaved = bookmarks.contains(work.id)
        let record = offlineBookmarkRecords[work.id] ?? OfflineBookmarkRecord(visibility: .public, tags: [])
        let registeredSet = Set(record.tags)
        var orderedNames = work.tags
        for tag in record.tags where !orderedNames.contains(tag) {
            orderedNames.append(tag)
        }
        let options = orderedNames.map { BookmarkTagOption(name: $0, isRegistered: registeredSet.contains($0)) }
        return BookmarkDetailInfo(
            isBookmarked: isSaved,
            visibility: record.visibility,
            tags: options
        )
    }

    func saveBookmark(
        for work: Artwork,
        visibility: PixivVisibility,
        tags: [String]
    ) async throws {
        let normalizedTags = deduplicatedStrings(tags)
        if isLiveMode {
            try await api.setBookmark(
                illustID: work.id,
                bookmarked: true,
                visibility: visibility,
                tags: normalizedTags
            )
            applyLiveBookmark(work, bookmarked: true, visibility: visibility)
            await loadBookmarkTags(visibility: bookmarkVisibility, force: true)
            return
        }

        bookmarks.insert(work.id)
        offlineBookmarkRecords[work.id] = OfflineBookmarkRecord(visibility: visibility, tags: normalizedTags)
        persistOfflineBookmarks()
    }

    func removeBookmark(for work: Artwork) async throws {
        if isLiveMode {
            try await api.setBookmark(illustID: work.id, bookmarked: false, visibility: .public, tags: [])
            applyLiveBookmark(work, bookmarked: false, visibility: .public)
            await loadBookmarkTags(visibility: bookmarkVisibility, force: true)
            return
        }

        bookmarks.remove(work.id)
        offlineBookmarkRecords.removeValue(forKey: work.id)
        persistOfflineBookmarks()
    }

    // MARK: - Artist Profile & Connections

    func loadArtistProfile(route: ArtistRoute) async throws -> ArtistProfile {
        if isLiveMode, let userID = route.id {
            let detail = try await api.userDetail(userID: userID)
            let followDetail = try? await api.followDetail(userID: userID)
            let followed = followDetail?.isFollowed ?? detail.isFollowed
            let visibility = followDetail?.visibility ?? .public
            setLiveFollowState(artistID: userID, followed: followed, visibility: visibility)
            return ArtistProfile(
                id: detail.id,
                name: detail.name,
                account: detail.account,
                avatar: detail.avatar,
                background: detail.background,
                bio: detail.bio,
                region: detail.region,
                job: detail.job,
                webpage: detail.webpage,
                twitterAccount: detail.twitterAccount,
                twitterURL: detail.twitterURL,
                totalIllusts: detail.totalIllusts,
                totalManga: detail.totalManga,
                totalNovels: detail.totalNovels,
                totalFollowUsers: detail.totalFollowUsers,
                totalPublicBookmarks: detail.totalPublicBookmarks,
                isFollowed: followed,
                followVisibility: visibility
            )
        }

        let artistWorks = catalog.works.filter { $0.artist == route.name }
        let sampleManga = offlineMangaWorks(for: route.name, baseWorks: artistWorks)
        let sampleCover = artistWorks.first?.media ?? route.avatar
        let totalBookmarks = artistWorks.reduce(0) { $0 + $1.totalBookmarks }
        return ArtistProfile(
            id: route.id,
            name: route.name,
            account: route.name.lowercased(),
            avatar: route.avatar ?? sampleCover,
            background: sampleCover,
            bio: "离线示例画师主页 · 共收录 \(artistWorks.count) 幅插画与 \(sampleManga.count) 部漫画作品，支持体验关注、私密关注与左右滑切换作品。",
            region: "东京",
            job: "自由插画师",
            webpage: URL(string: "https://shizuku.example/\(route.name.lowercased())"),
            twitterAccount: route.name.lowercased(),
            twitterURL: URL(string: "https://x.com/\(route.name.lowercased())"),
            totalIllusts: artistWorks.count,
            totalManga: sampleManga.count,
            totalNovels: 0,
            totalFollowUsers: max(catalogArtistNames().count - 1, 0),
            totalPublicBookmarks: totalBookmarks,
            isFollowed: following.contains(route.name),
            followVisibility: offlineFollowVisibility[route.name] ?? .public
        )
    }

    func loadArtistWorks(route: ArtistRoute, type: ArtistWorkType) async throws -> FeedPage {
        if isLiveMode, let userID = route.id {
            let page = try await api.userWorks(userID: userID, type: type)
            ingestStatuses(from: page.works)
            return FeedPage(works: deduplicated(page.works), nextURL: page.nextURL)
        }

        let works = catalog.works.filter { $0.artist == route.name }
        switch type {
        case .illust:
            return FeedPage(works: works, nextURL: nil)
        case .manga:
            return FeedPage(works: offlineMangaWorks(for: route.name, baseWorks: works), nextURL: nil)
        }
    }

    private func offlineMangaWorks(for artistName: String, baseWorks: [Artwork]) -> [Artwork] {
        let source = baseWorks.isEmpty ? Array(catalog.works.prefix(2)) : baseWorks
        let mangaTitles = [
            "海风与夏日的信 · 第 1 话",
            "午后四点半的电车 · 短篇",
            "雨夜微光记录 · 番外"
        ]
        return source.prefix(3).enumerated().map { index, work in
            let mangaMedia: ArtworkMedia = switch work.media {
            case let .asset(name): .asset(name)
            case .remote: .asset("shore")
            }
            let mangaTags: [String] = ["漫画"] + Array(work.tags.prefix(2))
            let mangaWidth = index.isMultiple(of: 2) ? 1200 : 1500
            let mangaHeight = index.isMultiple(of: 2) ? 1680 : 1050
            return Artwork(
                id: 20_000 + work.id,
                media: mangaMedia,
                pages: [mangaMedia, .asset("daybreak"), .asset("night")],
                avatar: work.avatar,
                title: mangaTitles[index % mangaTitles.count],
                type: "manga",
                caption: "离线示例漫画作品 · 支持多页阅读与左右滑动切换测试。",
                artist: artistName,
                artistID: work.artistID,
                date: work.date,
                tags: mangaTags,
                pageCount: 3,
                width: mangaWidth,
                height: mangaHeight,
                totalViews: max(work.totalViews / 2, 1200),
                totalBookmarks: max(work.totalBookmarks / 2, 320),
                series: work.series
            )
        }
    }

    func loadNextFeedPage(url: URL) async throws -> FeedPage {
        let page = try await api.nextPage(url: url)
        ingestStatuses(from: page.works)
        return FeedPage(works: deduplicated(page.works), nextURL: page.nextURL)
    }

    func loadUserConnections(
        userID: Int?,
        artistName: String,
        kind: UserConnectionKind,
        visibility: PixivVisibility
    ) async throws -> UserPreviewPage {
        if isLiveMode, let userID {
            let page = try await api.userConnections(userID: userID, kind: kind, visibility: visibility)
            for item in page.users where item.isFollowed {
                liveFollowingArtistIDs.insert(item.id)
            }
            return page
        }

        let peers = catalogArtistNames().filter { $0 != artistName }
        let items: [UserPreviewItem] = peers.enumerated().map { idx, name in
            let works = catalog.works.filter { $0.artist == name }
            return UserPreviewItem(
                id: 8000 + idx,
                name: name,
                account: name.lowercased(),
                avatar: works.first?.avatar ?? works.first?.media,
                isFollowed: following.contains(name),
                works: Array(works.prefix(3))
            )
        }
        return UserPreviewPage(users: items, nextURL: nil)
    }

    func loadNextUserConnections(url: URL) async throws -> UserPreviewPage {
        let page = try await api.nextUserConnectionsPage(url: url)
        for item in page.users where item.isFollowed {
            liveFollowingArtistIDs.insert(item.id)
        }
        return page
    }

    // MARK: - Comments

    func loadComments(for illustID: Int) async throws -> CommentPage {
        if isLiveMode {
            return try await api.comments(illustID: illustID)
        }
        let comments = offlineCommentsByWork[illustID] ?? []
        return CommentPage(totalComments: comments.count, comments: comments, nextURL: nil)
    }

    func loadCommentReplies(commentID: Int) async throws -> CommentPage {
        if isLiveMode {
            return try await api.commentReplies(commentID: commentID)
        }
        let replies = offlineRepliesByComment[commentID] ?? []
        return CommentPage(totalComments: replies.count, comments: replies, nextURL: nil)
    }

    func loadNextComments(url: URL) async throws -> CommentPage {
        try await api.nextCommentsPage(url: url)
    }

    func postComment(
        for illustID: Int,
        text: String,
        parentCommentID: Int?
    ) async throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if isLiveMode {
            try await api.postComment(illustID: illustID, comment: trimmed, parentCommentID: parentCommentID)
            return
        }

        nextOfflineCommentID += 1
        let newComment = ArtworkComment(
            id: nextOfflineCommentID,
            text: trimmed,
            date: "刚刚",
            userID: nil,
            userName: "我",
            userAccount: "local_user",
            userAvatar: nil,
            hasReplies: false,
            parentCommentText: nil,
            parentUserName: nil,
            stampURL: nil
        )

        if let parentCommentID {
            offlineRepliesByComment[parentCommentID, default: []].append(newComment)
            if var list = offlineCommentsByWork[illustID],
               let index = list.firstIndex(where: { $0.id == parentCommentID }) {
                let target = list[index]
                list[index] = ArtworkComment(
                    id: target.id,
                    text: target.text,
                    date: target.date,
                    userID: target.userID,
                    userName: target.userName,
                    userAccount: target.userAccount,
                    userAvatar: target.userAvatar,
                    hasReplies: true,
                    parentCommentText: target.parentCommentText,
                    parentUserName: target.parentUserName,
                    stampURL: target.stampURL
                )
                offlineCommentsByWork[illustID] = list
            }
        } else {
            offlineCommentsByWork[illustID, default: []].insert(newComment, at: 0)
        }
    }

    // MARK: - Search & Related

    func loadTrendingTopics(force: Bool = false) async {
        guard isLiveMode else { return }
        if !force, !trendingTopics.isEmpty { return }
        guard !trendingLoading else { return }

        trendingLoading = true
        defer { trendingLoading = false }

        do {
            trendingTopics = try await api.trendingTags()
        } catch {
            return
        }
    }

    private func matchesOfflineSearch(_ work: Artwork, term: String, options: PixivSearchOptions) -> Bool {
        let textMatch: Bool = switch options.target {
        case .partialTag:
            work.matches(term)
        case .exactTag:
            work.tags.contains { $0.caseInsensitiveCompare(term) == .orderedSame }
        case .titleAndCaption:
            work.title.localizedStandardContains(term) || work.caption.localizedStandardContains(term)
        }
        guard textMatch else { return false }
        if options.aiFilter == .excludeAI && work.isAIGenerated { return false }
        if !options.mediaFilter.matches(work) { return false }
        if options.bookmarkThreshold != .any && work.totalBookmarks < options.bookmarkThreshold.rawValue {
            return false
        }
        return true
    }

    func searchWorks(term: String, options: PixivSearchOptions = PixivSearchOptions()) async throws -> FeedPage {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        guard isLiveMode else {
            var filtered = catalog.works.filter { matchesOfflineSearch($0, term: trimmed, options: options) }
            switch options.sort {
            case .newest:
                filtered.sort { $0.id < $1.id }
            case .oldest:
                filtered.sort { $0.id > $1.id }
            case .popular, .popularMale, .popularFemale:
                filtered.sort { $0.totalBookmarks > $1.totalBookmarks }
            }
            return FeedPage(works: filtered, nextURL: nil)
        }
        let page = try await api.search(query: trimmed, options: options)
        ingestStatuses(from: page.works)
        let refined = page.works.filter { options.mediaFilter.matches($0) }
        return FeedPage(works: deduplicated(refined), nextURL: page.nextURL)
    }

    func searchPopularPreview(term: String, options: PixivSearchOptions = PixivSearchOptions()) async throws -> [Artwork] {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        guard isLiveMode else {
            return catalog.works
                .filter { $0.totalBookmarks > 0 && matchesOfflineSearch($0, term: trimmed, options: options) }
                .sorted {
                    if $0.totalBookmarks != $1.totalBookmarks {
                        return $0.totalBookmarks > $1.totalBookmarks
                    }
                    return $0.id < $1.id
                }
                .prefix(6)
                .map { $0 }
        }
        let page = try await api.searchPopularPreview(query: trimmed, options: options)
        ingestStatuses(from: page.works)
        return deduplicated(page.works.filter { options.mediaFilter.matches($0) })
    }

    func autocompleteTags(query: String) async -> [SearchSuggestion] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        guard isLiveMode else {
            var seen: Set<String> = []
            let candidates = catalog.works.flatMap(\.tags) + catalogArtistNames()
            return candidates
                .filter { $0.localizedStandardContains(trimmed) && seen.insert($0).inserted }
                .prefix(8)
                .map { SearchSuggestion(name: $0, translatedName: nil) }
        }
        do {
            return try await api.searchAutocomplete(query: trimmed)
        } catch {
            return []
        }
    }

    func searchUsers(query: String) async throws -> UserPreviewPage {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        guard isLiveMode else {
            let matchedArtists = catalogArtistNames().filter { $0.localizedStandardContains(trimmed) }
            let items: [UserPreviewItem] = matchedArtists.enumerated().map { idx, name in
                let works = catalog.works.filter { $0.artist == name }
                return UserPreviewItem(
                    id: 7000 + idx,
                    name: name,
                    account: name.lowercased(),
                    avatar: works.first?.avatar ?? works.first?.media,
                    isFollowed: following.contains(name),
                    works: Array(works.prefix(3))
                )
            }
            return UserPreviewPage(users: items, nextURL: nil)
        }
        let page = try await api.searchUsers(query: trimmed)
        for item in page.users where item.isFollowed {
            liveFollowingArtistIDs.insert(item.id)
        }
        return page
    }

    func lookupArtwork(id: Int) async throws -> Artwork {
        guard isLiveMode else {
            guard let work = catalog.works.first(where: { $0.id == id }) else {
                throw PixivAPIError.server(statusCode: 404, message: "离线示例中未找到作品 ID \(id)")
            }
            return work
        }
        let work = try await api.illustrationDetail(illustID: id)
        ingestStatuses(from: [work])
        return work
    }

    func nextSearchPage(url: URL) async throws -> FeedPage {
        let page = try await api.nextPage(url: url)
        ingestStatuses(from: page.works)
        return FeedPage(works: deduplicated(page.works), nextURL: page.nextURL)
    }

    func relatedWorks(for work: Artwork) async -> [Artwork] {
        guard isLiveMode else {
            return catalog.works.filter {
                $0.id != work.id && ($0.artist == work.artist || !Set($0.tags).isDisjoint(with: work.tags))
            }
        }
        do {
            let page = try await api.related(to: work.id)
            ingestStatuses(from: page.works)
            return deduplicated(page.works).filter { $0.id != work.id }
        } catch {
            return []
        }
    }

    func ugoiraMetadata(for illustID: Int) async throws -> UgoiraMetadata {
        guard isLiveMode else {
            throw PixivAPIError.authenticationRequired
        }
        return try await api.ugoiraMetadata(illustID: illustID)
    }

    // MARK: - Manga Series, Watchlist & Novels (M5)

    var offlineNovels: [NovelItem] {
        [
            NovelItem(
                id: 8101,
                title: "潮汐来信 · 第一章：海风与电车站",
                caption: "盛夏放学后在海边小站拾到的一封未寄出的信，讲述关于夏末与重逢的短篇连载。",
                cover: .asset("midsummer"),
                authorName: "青井",
                authorID: nil,
                authorAvatar: .asset("midsummer"),
                date: "7 月 27 日",
                tags: ["夏天", "海边", "青春"],
                textLength: 1280,
                pageCount: 2,
                totalViews: 4320,
                totalBookmarks: 680,
                xRestrict: 0,
                aiType: 1,
                series: ArtworkSeries(id: 7101, title: "潮汐来信"),
                initialBookmarked: false
            ),
            NovelItem(
                id: 8102,
                title: "潮汐来信 · 第二章：蓝色时刻的灯塔",
                caption: "日落之后到入夜之前，海平线尽头亮起第一束灯塔微光。",
                cover: .asset("azur"),
                authorName: "青井",
                authorID: nil,
                authorAvatar: .asset("midsummer"),
                date: "7 月 28 日",
                tags: ["星空", "海边", "连载"],
                textLength: 1460,
                pageCount: 2,
                totalViews: 3890,
                totalBookmarks: 590,
                xRestrict: 0,
                aiType: 1,
                series: ArtworkSeries(id: 7101, title: "潮汐来信"),
                initialBookmarked: false
            ),
            NovelItem(
                id: 8103,
                title: "樱花车站的失物招领处",
                caption: "春风吹过旧站台，站长抽屉里保存着二十年前的蓝色玻璃珠。",
                cover: .asset("bloom"),
                authorName: "花音",
                authorID: nil,
                authorAvatar: .asset("bloom"),
                date: "7 月 24 日",
                tags: ["樱花", "治愈", "短篇"],
                textLength: 920,
                pageCount: 1,
                totalViews: 2640,
                totalBookmarks: 410,
                xRestrict: 0,
                aiType: 1,
                series: nil,
                initialBookmarked: false
            )
        ]
    }

    var displayedMangaWatchlist: [MangaWatchlistItem] {
        if isLiveMode {
            return mangaWatchlist
        }
        guard offlineWatchedSeriesIDs.contains(7001) else { return [] }
        return [
            MangaWatchlistItem(
                id: 7001,
                title: "盛夏海岸物语",
                latestContentID: 112,
                lastPublishedDate: "7 月 27 日",
                publishedCount: 3,
                cover: .asset("midsummer"),
                authorName: "青井",
                authorID: nil
            )
        ]
    }

    func loadMangaSeries(id: Int) async throws -> MangaSeriesPage {
        if isLiveMode {
            let page = try await api.illustSeries(seriesID: id)
            ingestStatuses(from: page.works)
            return page
        }

        let seriesWorks = catalog.works.filter { $0.artist == "青井" }
        let detail = MangaSeriesDetail(
            id: id,
            title: "盛夏海岸物语",
            caption: "青井的盛夏海边插画与漫画合集，按时间顺序收录海岸线的清晨、白昼与黎明。",
            cover: .asset("midsummer"),
            workCount: seriesWorks.count,
            createDate: "7 月 27 日",
            author: ArtistRoute(id: nil, name: "青井", avatar: .asset("midsummer")),
            watchlistAdded: offlineWatchedSeriesIDs.contains(id)
        )
        return MangaSeriesPage(detail: detail, works: seriesWorks, nextURL: nil)
    }

    func loadMoreMangaSeries(url: URL) async throws -> MangaSeriesPage {
        let page = try await api.nextIllustSeriesPage(url: url)
        ingestStatuses(from: page.works)
        return page
    }

    func loadMangaWatchlist(force: Bool = false) async {
        guard isLiveMode else { return }
        if !force, !mangaWatchlist.isEmpty { return }
        guard !mangaWatchlistLoading else { return }

        mangaWatchlistLoading = true
        mangaWatchlistError = nil
        defer { mangaWatchlistLoading = false }

        do {
            let page = try await api.mangaWatchlist()
            var seen: Set<Int> = []
            mangaWatchlist = page.series.filter { seen.insert($0.id).inserted }
            mangaWatchlistNextURL = page.nextURL
        } catch is CancellationError {
            return
        } catch {
            mangaWatchlistError = error.localizedDescription
        }
    }

    func loadMoreMangaWatchlist() async {
        guard isLiveMode, let nextURL = mangaWatchlistNextURL, !mangaWatchlistPaging, !mangaWatchlistLoading else { return }
        mangaWatchlistPaging = true
        defer { mangaWatchlistPaging = false }

        do {
            let page = try await api.nextMangaWatchlistPage(url: nextURL)
            var seen = Set(mangaWatchlist.map(\.id))
            mangaWatchlist.append(contentsOf: page.series.filter { seen.insert($0.id).inserted })
            mangaWatchlistNextURL = page.nextURL
        } catch {
            return
        }
    }

    func setMangaWatchlist(seriesID: Int, watching: Bool) async throws {
        if isLiveMode {
            try await api.setMangaWatchlist(seriesID: seriesID, watching: watching)
            if !watching {
                mangaWatchlist.removeAll { $0.id == seriesID }
            }
            return
        }
        if watching {
            offlineWatchedSeriesIDs.insert(seriesID)
        } else {
            offlineWatchedSeriesIDs.remove(seriesID)
        }
        defaults.set(Array(offlineWatchedSeriesIDs), forKey: "demo.mangaWatchlist")
    }

    func displayedNovels(for feed: NovelFeedKind) -> [NovelItem] {
        if isLiveMode {
            return novelWorks[feed] ?? []
        }
        switch feed {
        case .recommended, .latest:
            return offlineNovels
        case .rankingDay, .rankingWeek:
            return offlineNovels.sorted { $0.totalBookmarks > $1.totalBookmarks }
        case .following:
            return offlineNovels.filter { following.contains($0.authorName) }
        case .bookmarks:
            return offlineNovels.filter { offlineNovelBookmarks.contains($0.id) }
        }
    }

    func isNovelBookmarked(_ novel: NovelItem) -> Bool {
        isLiveMode ? liveNovelBookmarks.contains(novel.id) : offlineNovelBookmarks.contains(novel.id)
    }

    func toggleNovelBookmark(_ novel: NovelItem) {
        if isLiveMode {
            let next = !liveNovelBookmarks.contains(novel.id)
            if next {
                liveNovelBookmarks.insert(novel.id)
            } else {
                liveNovelBookmarks.remove(novel.id)
            }
            Task {
                do {
                    try await api.setNovelBookmark(novelID: novel.id, bookmarked: next)
                } catch is CancellationError {
                    return
                } catch {
                    if next {
                        liveNovelBookmarks.remove(novel.id)
                    } else {
                        liveNovelBookmarks.insert(novel.id)
                    }
                    actionError = error.localizedDescription
                }
            }
            return
        }

        if !offlineNovelBookmarks.insert(novel.id).inserted {
            offlineNovelBookmarks.remove(novel.id)
        }
        defaults.set(Array(offlineNovelBookmarks), forKey: "demo.novelBookmarks")
    }

    func loadNovels(feed: NovelFeedKind, force: Bool = false) async {
        guard isLiveMode else { return }
        if !force, let existing = novelWorks[feed], !existing.isEmpty { return }
        guard !novelLoading.contains(feed) else { return }

        novelLoading.insert(feed)
        novelError[feed] = nil
        defer { novelLoading.remove(feed) }

        do {
            let page = try await api.novels(feed: feed, userID: auth.userID)
            ingestNovelStatuses(from: page.novels)
            novelWorks[feed] = deduplicatedNovels(page.novels)
            novelNextURL[feed] = page.nextURL
        } catch is CancellationError {
            return
        } catch {
            novelError[feed] = error.localizedDescription
        }
    }

    func loadMoreNovels(feed: NovelFeedKind) async {
        guard isLiveMode,
              let nextURL = novelNextURL[feed],
              !novelPaging.contains(feed),
              !novelLoading.contains(feed)
        else { return }

        novelPaging.insert(feed)
        defer { novelPaging.remove(feed) }

        do {
            let page = try await api.nextNovelsPage(url: nextURL)
            ingestNovelStatuses(from: page.novels)
            novelWorks[feed] = deduplicatedNovels((novelWorks[feed] ?? []) + page.novels)
            novelNextURL[feed] = page.nextURL
        } catch {
            return
        }
    }

    func searchNovels(term: String) async throws -> NovelPage {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        guard isLiveMode else {
            let matched = offlineNovels.filter { novel in
                novel.title.localizedStandardContains(trimmed)
                    || novel.authorName.localizedStandardContains(trimmed)
                    || novel.caption.localizedStandardContains(trimmed)
                    || novel.tags.contains { $0.localizedStandardContains(trimmed) }
            }
            return NovelPage(novels: matched, nextURL: nil)
        }
        let page = try await api.searchNovels(query: trimmed)
        ingestNovelStatuses(from: page.novels)
        return NovelPage(novels: deduplicatedNovels(page.novels), nextURL: page.nextURL)
    }

    func nextNovelsPage(url: URL) async throws -> NovelPage {
        let page = try await api.nextNovelsPage(url: url)
        ingestNovelStatuses(from: page.novels)
        return NovelPage(novels: deduplicatedNovels(page.novels), nextURL: page.nextURL)
    }

    func loadNovelSeries(seriesID: Int) async throws -> [NovelItem] {
        if isLiveMode {
            var collected: [NovelItem] = []
            var page = try await api.novelSeries(seriesID: seriesID)
            ingestNovelStatuses(from: page.novels)
            collected.append(contentsOf: page.novels)
            var hops = 0
            while let next = page.nextURL, hops < 5 {
                page = try await api.nextNovelsPage(url: next)
                ingestNovelStatuses(from: page.novels)
                collected.append(contentsOf: page.novels)
                hops += 1
            }
            return deduplicatedNovels(collected)
        }
        return offlineNovels.filter { $0.series?.id == seriesID }
    }

    func loadNovelDocument(novelID: Int) async throws -> NovelDocument {
        if isLiveMode {
            return try await api.novelDocument(novelID: novelID)
        }

        let sampleText: String = switch novelID {
        case 8101:
            """
            [chapter:第一章 · 海风与电车站]
            盛夏的午后，沿着海岸线行驶的电车缓缓驶入无人小站。站台外侧的电线杆在积雨云下投出修长的影子，远处海面闪烁着细碎的[[rb:雫>しずく]]般的反光。

            我在候车长椅的角落发现了一封没有贴邮票的信封，封口只用蓝色胶带轻轻粘着。

            [pixivimage:101]
            [newpage]
            [chapter:尾声 · 寄给下一个夏天]
            展开信纸，里面只写着短短两行字：「如果你也在七月末的海边听见潮声，请把这封信带到灯塔下吧。」

            海风吹动纸页，远方列车汽笛响起，新的旅程就在那一刻悄然开始。
            """
        case 8102:
            """
            [chapter:第二章 · 蓝色时刻的灯塔]
            太阳落入海平面后的十五分钟，天空染上一层通透的群青色。灯塔的旋转光束掠过防波堤，照亮了石阶上早已等待的身影。

            [pixivimage:103]
            [newpage]
            「你果然带着那封信来了。」对方微笑着抬起头，头顶是刚刚亮起的夏夜星空。
            """
        default:
            """
            [chapter:春风与蓝色玻璃珠]
            樱花季的最后一天，旧车站的失物招领箱里静静躺着一枚透亮的蓝色玻璃珠。透过它望向天空，云朵和花瓣仿佛都停驻在了永不褪色的春天里。
            """
        }
        return NovelDocumentParser.parse(rawText: sampleText)
    }

    func savedNovelPage(for novelID: Int) -> Int {
        defaults.integer(forKey: "novel.progress.\(novelID)")
    }

    func saveNovelPage(_ pageIndex: Int, for novelID: Int) {
        defaults.set(max(pageIndex, 0), forKey: "novel.progress.\(novelID)")
    }

    private func ingestNovelStatuses(from novels: [NovelItem]) {
        for novel in novels where novel.initialBookmarked {
            liveNovelBookmarks.insert(novel.id)
        }
    }

    private func deduplicatedNovels(_ novels: [NovelItem]) -> [NovelItem] {
        var seen: Set<Int> = []
        return novels.filter { seen.insert($0.id).inserted }
    }

    // MARK: - Private Helpers

    private func seedOfflineComments() {
        offlineCommentsByWork[101] = [
            ArtworkComment(
                id: 5001,
                text: "海面和云层的光影层次太通透了，三张差分都很喜欢！",
                date: "2026-07-27 14:20",
                userID: nil,
                userName: "日和",
                userAccount: "hiyori",
                userAvatar: .asset("ember"),
                hasReplies: true,
                parentCommentText: nil,
                parentUserName: nil,
                stampURL: nil
            ),
            ArtworkComment(
                id: 5002,
                text: "电线剪影配盛夏蓝天很有氛围感。",
                date: "2026-07-27 16:05",
                userID: nil,
                userName: "nagi",
                userAccount: "nagi",
                userAvatar: .asset("azur"),
                hasReplies: false,
                parentCommentText: nil,
                parentUserName: nil,
                stampURL: nil
            )
        ]
        offlineRepliesByComment[5001] = [
            ArtworkComment(
                id: 5101,
                text: "谢谢喜欢！海岸线那张改了好几版色调。",
                date: "2026-07-27 15:02",
                userID: nil,
                userName: "青井",
                userAccount: "aoi",
                userAvatar: .asset("midsummer"),
                hasReplies: false,
                parentCommentText: "海面和云层的光影层次太通透了，三张差分都很喜欢！",
                parentUserName: "日和",
                stampURL: nil
            )
        ]
    }

    private func catalogArtistNames() -> [String] {
        var seen: Set<String> = []
        return catalog.works.map(\.artist).filter { seen.insert($0).inserted }
    }

    private func setOfflineFollow(artistName: String, followed: Bool, visibility: PixivVisibility) {
        if followed {
            following.insert(artistName)
            offlineFollowVisibility[artistName] = visibility
        } else {
            following.remove(artistName)
            offlineFollowVisibility.removeValue(forKey: artistName)
        }
        defaults.set(Array(following), forKey: "demo.following")
        if let encoded = try? JSONEncoder().encode(offlineFollowVisibility) {
            defaults.set(encoded, forKey: "demo.followVisibility")
        }
    }

    private func persistOfflineBookmarks() {
        defaults.set(Array(bookmarks), forKey: "demo.bookmarks")
        if let encoded = try? JSONEncoder().encode(offlineBookmarkRecords) {
            defaults.set(encoded, forKey: "demo.bookmarkRecords")
        }
    }

    private func ingestStatuses(from works: [Artwork]) {
        for work in works {
            if work.initialBookmarked {
                liveBookmarks.insert(work.id)
            }
            if work.initialFollowed, let artistID = work.artistID {
                liveFollowingArtistIDs.insert(artistID)
            }
        }
    }

    private func applyLiveBookmark(_ work: Artwork, bookmarked: Bool, visibility: PixivVisibility) {
        if bookmarked {
            liveBookmarks.insert(work.id)
            let targetKey = BookmarkFeedKey(visibility: visibility, tag: nil)
            if var list = bookmarksFeedByKey[targetKey], !list.contains(where: { $0.id == work.id }) {
                list.insert(work, at: 0)
                bookmarksFeedByKey[targetKey] = list
            }
            for key in bookmarksFeedByKey.keys where key.visibility != visibility {
                bookmarksFeedByKey[key]?.removeAll { $0.id == work.id }
            }
        } else {
            liveBookmarks.remove(work.id)
            for key in bookmarksFeedByKey.keys {
                bookmarksFeedByKey[key]?.removeAll { $0.id == work.id }
            }
        }
    }

    private func setLiveFollowState(artistID: Int, followed: Bool, visibility: PixivVisibility) {
        if followed {
            liveFollowingArtistIDs.insert(artistID)
            liveFollowVisibilityByUserID[artistID] = visibility
        } else {
            liveFollowingArtistIDs.remove(artistID)
            liveFollowVisibilityByUserID.removeValue(forKey: artistID)
        }
    }

    private func deduplicated(_ works: [Artwork]) -> [Artwork] {
        var seen: Set<Int> = []
        return works.filter { seen.insert($0.id).inserted }
    }

    private func deduplicatedStrings(_ items: [String]) -> [String] {
        var seen: Set<String> = []
        return items
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}
