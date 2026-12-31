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

    func ranking(period: RankingPeriod) async throws -> FeedPage {
        FeedPage(works: [Self.makeWork(id: 601, title: "Top")], nextURL: nil)
    }

    func followingFeed() async throws -> FeedPage { .empty }
    func bookmarks(userID: Int) async throws -> FeedPage { .empty }
    func related(to illustID: Int) async throws -> FeedPage { .empty }
    func search(query: String) async throws -> FeedPage { .empty }
    func trendingTags() async throws -> [TrendingTopic] { [] }
    func ugoiraMetadata(illustID: Int) async throws -> UgoiraMetadata {
        UgoiraMetadata(
            zipURL: URL(string: "https://i.pximg.net/img-zip-ugoira/\(illustID).zip")!,
            frames: [UgoiraFrame(file: "000000.jpg", delayMs: 60)]
        )
    }

    func nextPage(url: URL) async throws -> FeedPage {
        FeedPage(
            works: [Self.makeWork(id: 502, title: "Dup"), Self.makeWork(id: 503, title: "C")],
            nextURL: nil
        )
    }

    func setBookmark(illustID: Int, bookmarked: Bool) async throws {
        if failMutations { throw PixivAPIError.server(statusCode: 500, message: "boom") }
    }

    func setFollow(userID: Int, followed: Bool) async throws {
        if failMutations { throw PixivAPIError.server(statusCode: 500, message: "boom") }
    }
}
