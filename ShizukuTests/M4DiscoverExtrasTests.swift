import Foundation
import Testing
@testable import Shizuku

@Suite("M4 发现页特辑与推荐画师")
struct M4DiscoverExtrasTests {
    @Test("Pixivision 特辑列表与分页接口解码")
    func spotlightArticlesDecodingAndPaging() async throws {
        let session = MockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let body: String
            if path == "/v1/spotlight/articles" && items.contains(where: { $0.name == "offset" }) {
                body = """
                {
                  "spotlight_articles": [
                    {
                      "id": 2002,
                      "title": "第二页特辑",
                      "pure_title": "夏日晴空特辑",
                      "thumbnail": "https://i.pximg.net/c/540x540/sp2.jpg",
                      "article_url": "https://www.pixivision.net/zh/a/2002",
                      "publish_date": "2026-07-26T10:00:00+09:00",
                      "category": "illustration",
                      "subcategory_label": "插画"
                    }
                  ],
                  "next_url": null
                }
                """
            } else {
                #expect(items.first(where: { $0.name == "category" })?.value == "all")
                body = """
                {
                  "spotlight_articles": [
                    {
                      "id": 2001,
                      "title": "原始标题",
                      "pure_title": "蓝色海岸线特辑",
                      "thumbnail": "https://i.pximg.net/c/540x540/sp1.jpg",
                      "article_url": "https://www.pixivision.net/zh/a/2001",
                      "publish_date": "2026-07-27T10:00:00+09:00",
                      "category": "illustration",
                      "subcategory_label": "推荐特辑"
                    }
                  ],
                  "next_url": "https://app-api.pixiv.net/v1/spotlight/articles?category=all&offset=10"
                }
                """
            }
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(body.utf8))
        }

        let client = PixivAPIClient(
            session: session,
            tokenProvider: { "tok" },
            tokenRefresher: { "tok" }
        )

        let firstPage = try await client.spotlightArticles()
        #expect(firstPage.articles.count == 1)
        #expect(firstPage.articles[0].id == 2001)
        #expect(firstPage.articles[0].title == "蓝色海岸线特辑")
        #expect(firstPage.articles[0].subcategoryLabel == "推荐特辑")
        let nextURL = try #require(firstPage.nextURL)

        let secondPage = try await client.nextSpotlightArticlesPage(url: nextURL)
        #expect(secondPage.articles.map(\.id) == [2002])
        #expect(secondPage.nextURL == nil)
    }

    @Test("推荐画师接口解码并过滤屏蔽用户")
    func recommendedUsersDecoding() async throws {
        let session = MockURLProtocol.makeSession { request in
            #expect(request.url?.path == "/v1/user/recommended")
            let body = """
            {
              "user_previews": [
                {
                  "user": {
                    "id": 9101,
                    "name": "花音",
                    "account": "kanon",
                    "profile_image_urls": { "medium": "https://i.pximg.net/user/kanon.jpg" },
                    "is_followed": false
                  },
                  "illusts": [
                    {
                      "id": 4001,
                      "title": "樱花雨",
                      "image_urls": { "large": "https://i.pximg.net/c/600x1200/4001.jpg" },
                      "user": { "id": 9101, "name": "花音", "account": "kanon", "profile_image_urls": {} },
                      "tags": [],
                      "create_date": "2026-07-27T12:00:00+09:00",
                      "page_count": 1,
                      "meta_pages": [],
                      "is_bookmarked": false,
                      "is_muted": false
                    }
                  ],
                  "is_muted": false
                },
                {
                  "user": { "id": 9999, "name": "Muted", "account": "muted", "profile_image_urls": {} },
                  "illusts": [],
                  "is_muted": true
                }
              ],
              "next_url": "https://app-api.pixiv.net/v1/user/recommended?offset=30"
            }
            """
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(body.utf8))
        }

        let client = PixivAPIClient(
            session: session,
            tokenProvider: { "tok" },
            tokenRefresher: { "tok" }
        )

        let page = try await client.recommendedUsers()
        #expect(page.users.map(\.id) == [9101])
        #expect(page.users[0].works.map(\.id) == [4001])
        #expect(page.nextURL != nil)
    }

    @Test("离线模式下特辑列表、推荐画师与发现页标签推荐闭环")
    @MainActor
    func offlineDiscoverExtras() {
        let auth = AuthSession(credentialStore: InMemoryCredentialStore())
        let defaults = UserDefaults(suiteName: "Shizuku.M4Tests.\(UUID().uuidString)")!
        let library = Library(
            catalog: SampleCatalog(),
            auth: auth,
            api: PixivAPIClient(tokenProvider: { "" }, tokenRefresher: { "" }),
            defaults: defaults
        )

        #expect(library.displayedSpotlightArticles.count == 3)
        #expect(library.displayedSpotlightArticles.allSatisfy { $0.isOfflineSample })
        #expect(!library.displayedRecommendedUsers.isEmpty)
        #expect(library.discoverTagTopics.map(\.tag).contains("星空"))
    }
}
