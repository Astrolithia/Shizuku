import Foundation
import Testing
@testable import Shizuku

@Suite("Library 离线与在线切换")
struct LibraryIntegrationTests {
    @Test("登录后加载真实推荐/排行榜，并在收藏失败时自动回滚")
    @MainActor
    func liveFeedsAndBookmarkRollback() async throws {
        let account = PixivAccount(
            id: "1001",
            name: "Shiro",
            account: "shiro",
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
        #expect(auth.isSignedIn)

        let stub = StubPixivService()
        let defaults = UserDefaults(suiteName: "Shizuku.Tests.\(UUID().uuidString)")!
        let library = Library(catalog: SampleCatalog(), auth: auth, api: stub, defaults: defaults)

        await library.loadDiscover(.recommended)
        await library.loadRanking(.week)

        #expect(library.discoverWorks[.recommended]?.map(\.id) == [501, 502])
        #expect(library.rankingWorks[.week]?.map(\.id) == [601])

        await library.loadMoreDiscover(.recommended)
        #expect(library.discoverWorks[.recommended]?.map(\.id) == [501, 502, 503])

        let first = try #require(library.discoverWorks[.recommended]?.first)
        #expect(!library.isBookmarked(first))
        stub.failMutations = true
        library.toggleBookmark(first)
        #expect(library.isBookmarked(first))

        try await Task.sleep(for: .milliseconds(50))
        #expect(!library.isBookmarked(first))
        #expect(library.actionError != nil)

        auth.signOut()
        library.clearLiveCaches()
        #expect(!library.isLiveMode)
        #expect(library.discoverWorks.isEmpty)
        #expect(library.rankingWorks.isEmpty)
    }
}

private final class StubPixivService: PixivServiceProtocol, @unchecked Sendable {
    var failMutations = false

    private static func makeWork(id: Int, title: String) -> Artwork {
        Artwork(
            id: id,
            media: .remote(
                preview: URL(string: "https://i.pximg.net/p/\(id).jpg")!,
                full: URL(string: "https://i.pximg.net/o/\(id).jpg")!
            ),
            title: title,
            artist: "Author \(id)",
            artistID: id * 10,
            date: "7 月 27 日",
            tags: ["原创"]
        )
    }

    func recommended(kind: DiscoverFeedKind) async throws -> FeedPage {
        FeedPage(
            works: [Self.makeWork(id: 501, title: "A"), Self.makeWork(id: 502, title: "B")],
            nextURL: URL(string: "https://app-api.pixiv.net/v1/illust/recommended?offset=2")
        )
    }

    func ranking(period: RankingPeriod, date: String?) async throws -> FeedPage {
        FeedPage(works: [Self.makeWork(id: 601, title: "Top")], nextURL: nil)
    }

    func followingFeed(scope: FollowingFeedScope) async throws -> FeedPage { .empty }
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
        Self.makeWork(id: illustID, title: "Detail \(illustID)")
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
            id: novelID,
            title: "Novel \(novelID)",
            caption: "",
            cover: nil,
            authorName: "Author",
            authorID: 1,
            authorAvatar: nil,
            date: "",
            tags: [],
            textLength: 100,
            pageCount: 1,
            totalViews: 0,
            totalBookmarks: 0,
            xRestrict: 0,
            aiType: 0,
            series: nil,
            initialBookmarked: false
        )
    }
    func novelDocument(novelID: Int) async throws -> NovelDocument { NovelDocument(pages: [[]]) }
    func setNovelBookmark(novelID: Int, bookmarked: Bool) async throws {}
    func trendingTags() async throws -> [TrendingTopic] { [] }
    func ugoiraMetadata(illustID: Int) async throws -> UgoiraMetadata {
        UgoiraMetadata(
            zipURL: URL(string: "https://i.pximg.net/img-zip-ugoira/\(illustID).zip")!,
            frames: [UgoiraFrame(file: "000000.jpg", delayMs: 60)]
        )
    }
    func userDetail(userID: Int) async throws -> ArtistProfile {
        ArtistProfile(
            id: userID,
            name: "Author \(userID)",
            account: "author_\(userID)",
            avatar: nil,
            background: nil,
            bio: "",
            region: nil,
            job: nil,
            webpage: nil,
            twitterAccount: nil,
            twitterURL: nil,
            totalIllusts: 1,
            totalManga: 0,
            totalNovels: 0,
            totalFollowUsers: 0,
            totalPublicBookmarks: 0,
            isFollowed: false,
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

    func nextPage(url: URL) async throws -> FeedPage {
        FeedPage(
            works: [Self.makeWork(id: 502, title: "Dup"), Self.makeWork(id: 503, title: "C")],
            nextURL: nil
        )
    }

    func setBookmark(illustID: Int, bookmarked: Bool, visibility: PixivVisibility, tags: [String]) async throws {
        if failMutations { throw PixivAPIError.server(statusCode: 500, message: "boom") }
    }

    func setFollow(userID: Int, followed: Bool, visibility: PixivVisibility) async throws {
        if failMutations { throw PixivAPIError.server(statusCode: 500, message: "boom") }
    }
}
