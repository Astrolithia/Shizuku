import Foundation
import Observation

@MainActor
@Observable
final class Library {
    let catalog: any ArtworkCatalog
    let auth: AuthSession
    private let api: any PixivServiceProtocol
    private let defaults: UserDefaults

    // Local offline preview state (persisted in UserDefaults)
    private(set) var bookmarks: Set<Int>
    private(set) var offlineBookmarkRecords: [Int: OfflineBookmarkRecord]
    private(set) var following: Set<String>
    private(set) var offlineFollowVisibility: [String: PixivVisibility]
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

    private(set) var rankingWorks: [RankingPeriod: [Artwork]] = [:]
    private(set) var rankingWorksByKey: [RankingQueryKey: [Artwork]] = [:]
    private(set) var rankingNextURLByKey: [RankingQueryKey: URL] = [:]
    private(set) var rankingLoadingKeys: Set<RankingQueryKey> = []
    private(set) var rankingPagingKeys: Set<RankingQueryKey> = []
    private(set) var rankingErrorByKey: [RankingQueryKey: String] = [:]

    private(set) var followingScope: FollowingFeedScope = .all
    private(set) var followingFeed: [Artwork] = []
    private(set) var followingNextURL: URL?
    private(set) var followingLoading = false
    private(set) var followingPaging = false
    private(set) var followingError: String?

    private(set) var bookmarkVisibility: PixivVisibility = .public
    private(set) var selectedBookmarkTag: String?
    private(set) var bookmarksFeed: [Artwork] = []
    private(set) var bookmarksNextURL: URL?
    private(set) var bookmarksLoading = false
    private(set) var bookmarksPaging = false
    private(set) var bookmarksError: String?
    private(set) var bookmarkTags: [BookmarkTagCount] = []
    private(set) var bookmarkTagsLoading = false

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

    private(set) var liveBookmarks: Set<Int> = []
    private(set) var liveFollowingArtistIDs: Set<Int> = []
    private(set) var liveFollowVisibilityByUserID: [Int: PixivVisibility] = [:]
    var actionError: String?

    init(
        catalog: any ArtworkCatalog,
        auth: AuthSession,
        api: any PixivServiceProtocol,
        defaults: UserDefaults = .standard
    ) {
        self.catalog = catalog
        self.auth = auth
        self.api = api
        self.defaults = defaults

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

    func clearLiveCaches() {
        discoverWorks = [:]
        discoverNextURL = [:]
        discoverLoading = []
        discoverPaging = []
        discoverError = [:]

        rankingWorks = [:]
        rankingWorksByKey = [:]
        rankingNextURLByKey = [:]
        rankingLoadingKeys = []
        rankingPagingKeys = []
        rankingErrorByKey = [:]

        followingScope = .all
        followingFeed = []
        followingNextURL = nil
        followingLoading = false
        followingPaging = false
        followingError = nil

        bookmarkVisibility = .public
        selectedBookmarkTag = nil
        bookmarksFeed = []
        bookmarksNextURL = nil
        bookmarksLoading = false
        bookmarksPaging = false
        bookmarksError = nil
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
        liveBookmarks = []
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

    func loadDiscover(_ kind: DiscoverFeedKind, force: Bool = false) async {
        guard isLiveMode else { return }
        if !force, let existing = discoverWorks[kind], !existing.isEmpty { return }
        guard !discoverLoading.contains(kind) else { return }

        discoverLoading.insert(kind)
        discoverError[kind] = nil
        defer { discoverLoading.remove(kind) }

        do {
            let page = try await api.recommended(kind: kind)
            ingestStatuses(from: page.works)
            discoverWorks[kind] = deduplicated(page.works)
            discoverNextURL[kind] = page.nextURL
        } catch is CancellationError {
            return
        } catch {
            discoverError[kind] = error.localizedDescription
        }
    }

    func loadMoreDiscover(_ kind: DiscoverFeedKind) async {
        guard isLiveMode,
              let nextURL = discoverNextURL[kind],
              !discoverPaging.contains(kind),
              !discoverLoading.contains(kind)
        else { return }

        discoverPaging.insert(kind)
        defer { discoverPaging.remove(kind) }

        do {
            let page = try await api.nextPage(url: nextURL)
            ingestStatuses(from: page.works)
            let merged = (discoverWorks[kind] ?? []) + page.works
            discoverWorks[kind] = deduplicated(merged)
            discoverNextURL[kind] = page.nextURL
        } catch is CancellationError {
            return
        } catch {
            actionError = error.localizedDescription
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

    func loadRanking(_ period: RankingPeriod, date: Date? = nil, force: Bool = false) async {
        guard isLiveMode else { return }
        let key = RankingQueryKey(period: period, date: date)
        if !force, let existing = rankingWorksByKey[key], !existing.isEmpty { return }
        guard !rankingLoadingKeys.contains(key) else { return }

        rankingLoadingKeys.insert(key)
        rankingErrorByKey[key] = nil
        defer { rankingLoadingKeys.remove(key) }

        do {
            let page = try await api.ranking(period: period, date: key.dateKey)
            ingestStatuses(from: page.works)
            let deduped = deduplicated(page.works)
            rankingWorksByKey[key] = deduped
            if key.dateKey == nil {
                rankingWorks[period] = deduped
            }
            rankingNextURLByKey[key] = page.nextURL
        } catch is CancellationError {
            return
        } catch {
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

        rankingPagingKeys.insert(key)
        defer { rankingPagingKeys.remove(key) }

        do {
            let page = try await api.nextPage(url: nextURL)
            ingestStatuses(from: page.works)
            let merged = deduplicated((rankingWorksByKey[key] ?? []) + page.works)
            rankingWorksByKey[key] = merged
            if key.dateKey == nil {
                rankingWorks[period] = merged
            }
            rankingNextURLByKey[key] = page.nextURL
        } catch is CancellationError {
            return
        } catch {
            actionError = error.localizedDescription
        }
    }

    // MARK: - Following & Bookmarks

    func loadFollowingFeed(scope: FollowingFeedScope? = nil, force: Bool = false) async {
        let targetScope = scope ?? followingScope
        let scopeChanged = targetScope != followingScope
        followingScope = targetScope

        guard isLiveMode else { return }
        if !force, !scopeChanged, !followingFeed.isEmpty { return }
        guard !followingLoading else { return }

        followingLoading = true
        followingError = nil
        if scopeChanged {
            followingFeed = []
            followingNextURL = nil
        }
        defer { followingLoading = false }

        do {
            let page = try await api.followingFeed(scope: targetScope)
            ingestStatuses(from: page.works)
            followingFeed = deduplicated(page.works)
            followingNextURL = page.nextURL
        } catch is CancellationError {
            return
        } catch {
            followingError = error.localizedDescription
        }
    }

    func loadMoreFollowingFeed() async {
        guard isLiveMode, let nextURL = followingNextURL, !followingPaging, !followingLoading else { return }
        followingPaging = true
        defer { followingPaging = false }

        do {
            let page = try await api.nextPage(url: nextURL)
            ingestStatuses(from: page.works)
            followingFeed = deduplicated(followingFeed + page.works)
            followingNextURL = page.nextURL
        } catch is CancellationError {
            return
        } catch {
            actionError = error.localizedDescription
        }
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
        let filterChanged = targetVisibility != bookmarkVisibility || targetTag != selectedBookmarkTag
        bookmarkVisibility = targetVisibility
        selectedBookmarkTag = targetTag

        guard isLiveMode, let userID = auth.userID else { return }
        if !force, !filterChanged, !bookmarksFeed.isEmpty { return }
        guard !bookmarksLoading else { return }

        bookmarksLoading = true
        bookmarksError = nil
        if filterChanged {
            bookmarksFeed = []
            bookmarksNextURL = nil
        }
        defer { bookmarksLoading = false }

        do {
            let page = try await api.bookmarks(userID: userID, visibility: targetVisibility, tag: targetTag)
            ingestStatuses(from: page.works)
            bookmarksFeed = deduplicated(page.works)
            bookmarksNextURL = page.nextURL
        } catch is CancellationError {
            return
        } catch {
            bookmarksError = error.localizedDescription
        }
    }

    func loadMoreBookmarksFeed() async {
        guard isLiveMode, let nextURL = bookmarksNextURL, !bookmarksPaging, !bookmarksLoading else { return }
        bookmarksPaging = true
        defer { bookmarksPaging = false }

        do {
            let page = try await api.nextPage(url: nextURL)
            ingestStatuses(from: page.works)
            bookmarksFeed = deduplicated(bookmarksFeed + page.works)
            bookmarksNextURL = page.nextURL
        } catch is CancellationError {
            return
        } catch {
            actionError = error.localizedDescription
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
        let sampleCover = artistWorks.first?.media ?? route.avatar
        let totalBookmarks = artistWorks.reduce(0) { $0 + $1.totalBookmarks }
        return ArtistProfile(
            id: route.id,
            name: route.name,
            account: route.name.lowercased(),
            avatar: route.avatar ?? sampleCover,
            background: sampleCover,
            bio: "离线示例画师主页 · 共收录 \(artistWorks.count) 幅插画作品，支持体验关注、私密关注与作品切换。",
            region: "东京",
            job: "插画师",
            webpage: nil,
            twitterAccount: nil,
            twitterURL: nil,
            totalIllusts: artistWorks.count,
            totalManga: 0,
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
            return .empty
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

    func searchWorks(term: String, options: PixivSearchOptions = PixivSearchOptions()) async throws -> FeedPage {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        guard isLiveMode else {
            var filtered = catalog.works.filter { work in
                let textMatch: Bool = switch options.target {
                case .partialTag:
                    work.matches(trimmed)
                case .exactTag:
                    work.tags.contains { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
                case .titleAndCaption:
                    work.title.localizedStandardContains(trimmed) || work.caption.localizedStandardContains(trimmed)
                }
                guard textMatch else { return false }
                if options.aiFilter == .excludeAI && work.isAIGenerated { return false }
                if !options.mediaFilter.matches(work) { return false }
                if options.bookmarkThreshold != .any && work.totalBookmarks < options.bookmarkThreshold.rawValue {
                    return false
                }
                return true
            }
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
                .filter { $0.matches(trimmed) && options.mediaFilter.matches($0) }
                .sorted { $0.totalBookmarks > $1.totalBookmarks }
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
            if visibility == bookmarkVisibility && selectedBookmarkTag == nil,
               !bookmarksFeed.contains(where: { $0.id == work.id }) {
                bookmarksFeed.insert(work, at: 0)
            } else if visibility != bookmarkVisibility {
                bookmarksFeed.removeAll { $0.id == work.id }
            }
        } else {
            liveBookmarks.remove(work.id)
            bookmarksFeed.removeAll { $0.id == work.id }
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
