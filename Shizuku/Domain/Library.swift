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
    private(set) var following: Set<String>
    private(set) var recent: [String]

    // Live authenticated Pixiv state
    private(set) var discoverWorks: [DiscoverFeedKind: [Artwork]] = [:]
    private(set) var discoverNextURL: [DiscoverFeedKind: URL] = [:]
    private(set) var discoverLoading: Set<DiscoverFeedKind> = []
    private(set) var discoverPaging: Set<DiscoverFeedKind> = []
    private(set) var discoverError: [DiscoverFeedKind: String] = [:]

    private(set) var rankingWorks: [RankingPeriod: [Artwork]] = [:]
    private(set) var rankingNextURL: [RankingPeriod: URL] = [:]
    private(set) var rankingLoading: Set<RankingPeriod> = []
    private(set) var rankingPaging: Set<RankingPeriod> = []
    private(set) var rankingError: [RankingPeriod: String] = [:]

    private(set) var followingFeed: [Artwork] = []
    private(set) var followingNextURL: URL?
    private(set) var followingLoading = false
    private(set) var followingPaging = false
    private(set) var followingError: String?

    private(set) var bookmarksFeed: [Artwork] = []
    private(set) var bookmarksNextURL: URL?
    private(set) var bookmarksLoading = false
    private(set) var bookmarksPaging = false
    private(set) var bookmarksError: String?

    private(set) var trendingTopics: [TrendingTopic] = []
    private(set) var trendingLoading = false

    private(set) var liveBookmarks: Set<Int> = []
    private(set) var liveFollowingArtistIDs: Set<Int> = []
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
        bookmarks = Set(defaults.array(forKey: "demo.bookmarks") as? [Int] ?? [])
        following = Set(defaults.stringArray(forKey: "demo.following") ?? [])
        recent = defaults.stringArray(forKey: "demo.recent") ?? []
    }

    var isLiveMode: Bool {
        auth.isSignedIn
    }

    func isBookmarked(_ work: Artwork) -> Bool {
        isLiveMode ? liveBookmarks.contains(work.id) : bookmarks.contains(work.id)
    }

    func isFollowing(_ work: Artwork) -> Bool {
        if isLiveMode, let artistID = work.artistID {
            return liveFollowingArtistIDs.contains(artistID)
        }
        return following.contains(work.artist)
    }

    func toggleBookmark(_ work: Artwork) {
        if isLiveMode {
            let nextState = !liveBookmarks.contains(work.id)
            applyLiveBookmark(work, bookmarked: nextState)
            Task {
                do {
                    try await api.setBookmark(illustID: work.id, bookmarked: nextState)
                } catch is CancellationError {
                    return
                } catch {
                    applyLiveBookmark(work, bookmarked: !nextState)
                    actionError = error.localizedDescription
                }
            }
            return
        }

        if !bookmarks.insert(work.id).inserted { bookmarks.remove(work.id) }
        defaults.set(Array(bookmarks), forKey: "demo.bookmarks")
    }

    func toggleFollowing(_ work: Artwork) {
        if isLiveMode, let artistID = work.artistID {
            let nextState = !liveFollowingArtistIDs.contains(artistID)
            setLiveFollowState(artistID: artistID, followed: nextState)
            Task {
                do {
                    try await api.setFollow(userID: artistID, followed: nextState)
                } catch is CancellationError {
                    return
                } catch {
                    setLiveFollowState(artistID: artistID, followed: !nextState)
                    actionError = error.localizedDescription
                }
            }
            return
        }

        toggleFollowing(work.artist)
    }

    func toggleFollowing(_ artist: String) {
        if !following.insert(artist).inserted { following.remove(artist) }
        defaults.set(Array(following), forKey: "demo.following")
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
        rankingNextURL = [:]
        rankingLoading = []
        rankingPaging = []
        rankingError = [:]

        followingFeed = []
        followingNextURL = nil
        followingLoading = false
        followingPaging = false
        followingError = nil

        bookmarksFeed = []
        bookmarksNextURL = nil
        bookmarksLoading = false
        bookmarksPaging = false
        bookmarksError = nil

        trendingTopics = []
        trendingLoading = false
        liveBookmarks = []
        liveFollowingArtistIDs = []
        actionError = nil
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

    // MARK: - Ranking

    func loadRanking(_ period: RankingPeriod, force: Bool = false) async {
        guard isLiveMode else { return }
        if !force, let existing = rankingWorks[period], !existing.isEmpty { return }
        guard !rankingLoading.contains(period) else { return }

        rankingLoading.insert(period)
        rankingError[period] = nil
        defer { rankingLoading.remove(period) }

        do {
            let page = try await api.ranking(period: period)
            ingestStatuses(from: page.works)
            rankingWorks[period] = deduplicated(page.works)
            rankingNextURL[period] = page.nextURL
        } catch is CancellationError {
            return
        } catch {
            rankingError[period] = error.localizedDescription
        }
    }

    func loadMoreRanking(_ period: RankingPeriod) async {
        guard isLiveMode,
              let nextURL = rankingNextURL[period],
              !rankingPaging.contains(period),
              !rankingLoading.contains(period)
        else { return }

        rankingPaging.insert(period)
        defer { rankingPaging.remove(period) }

        do {
            let page = try await api.nextPage(url: nextURL)
            ingestStatuses(from: page.works)
            let merged = (rankingWorks[period] ?? []) + page.works
            rankingWorks[period] = deduplicated(merged)
            rankingNextURL[period] = page.nextURL
        } catch is CancellationError {
            return
        } catch {
            actionError = error.localizedDescription
        }
    }

    // MARK: - Following & Bookmarks

    func loadFollowingFeed(force: Bool = false) async {
        guard isLiveMode else { return }
        if !force, !followingFeed.isEmpty { return }
        guard !followingLoading else { return }

        followingLoading = true
        followingError = nil
        defer { followingLoading = false }

        do {
            let page = try await api.followingFeed()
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

    func loadBookmarksFeed(force: Bool = false) async {
        guard isLiveMode, let userID = auth.userID else { return }
        if !force, !bookmarksFeed.isEmpty { return }
        guard !bookmarksLoading else { return }

        bookmarksLoading = true
        bookmarksError = nil
        defer { bookmarksLoading = false }

        do {
            let page = try await api.bookmarks(userID: userID)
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

    func searchWorks(term: String) async throws -> FeedPage {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        guard isLiveMode else {
            return FeedPage(works: catalog.works.filter { $0.matches(trimmed) }, nextURL: nil)
        }
        let page = try await api.search(query: trimmed)
        ingestStatuses(from: page.works)
        return FeedPage(works: deduplicated(page.works), nextURL: page.nextURL)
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

    private func applyLiveBookmark(_ work: Artwork, bookmarked: Bool) {
        if bookmarked {
            liveBookmarks.insert(work.id)
            if !bookmarksFeed.contains(where: { $0.id == work.id }) {
                bookmarksFeed.insert(work, at: 0)
            }
        } else {
            liveBookmarks.remove(work.id)
            bookmarksFeed.removeAll { $0.id == work.id }
        }
    }

    private func setLiveFollowState(artistID: Int, followed: Bool) {
        if followed {
            liveFollowingArtistIDs.insert(artistID)
        } else {
            liveFollowingArtistIDs.remove(artistID)
        }
    }

    private func deduplicated(_ works: [Artwork]) -> [Artwork] {
        var seen: Set<Int> = []
        return works.filter { seen.insert($0.id).inserted }
    }
}
