import Foundation
import Testing
@testable import Shizuku

@Suite("M3 搜索增强与排行榜补全")
struct M3SearchAndRankingTests {
    @Test("ID 与 Pixiv 链接直达解析")
    func directIDParsing() {
        #expect(DirectIDParser.parse("12345678") == .numeric(12345678))
        #expect(DirectIDParser.parse("https://www.pixiv.net/artworks/98765432") == .artwork(98765432))
        #expect(DirectIDParser.parse("https://www.pixiv.net/en/artworks/555111") == .artwork(555111))
        #expect(DirectIDParser.parse("https://www.pixiv.net/users/424242") == .artist(424242))
        #expect(DirectIDParser.parse("https://www.pixiv.net/member_illust.php?mode=medium&illust_id=334455") == .artwork(334455))
        #expect(DirectIDParser.parse("星空") == nil)
        #expect(DirectIDParser.parse("0") == nil)
    }

    @Test("搜索自动补全、高级筛选、热门预览、用户搜索、作品直达与历史榜单参数")
    func m3EndpointsAndQueryParameters() async throws {
        let session = MockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            func queryValue(_ name: String) -> String? {
                items.first(where: { $0.name == name })?.value
            }

            let body: String
            switch path {
            case "/v2/search/autocomplete":
                #expect(queryValue("word") == "初音")
                body = """
                {
                  "tags": [
                    { "name": "初音ミク", "translated_name": "初音未来" },
                    { "name": "初音ミク1000users入り", "translated_name": null }
                  ]
                }
                """
            case "/v1/search/illust":
                #expect(queryValue("search_target") == "exact_match_for_tags")
                #expect(queryValue("sort") == "popular_desc")
                #expect(queryValue("search_ai_type") == "1")
                #expect(queryValue("word") == "星空 1000users入り")
                #expect(queryValue("start_date") != nil)
                #expect(queryValue("end_date") != nil)
                body = Self.sampleFeedJSON(id: 3001, title: "高级搜索命中")
            case "/v1/search/popular-preview/illust":
                #expect(queryValue("word") == "星空 1000users入り")
                body = Self.sampleFeedJSON(id: 3002, title: "热门预览作品")
            case "/v1/search/user":
                #expect(queryValue("word") == "青井")
                body = """
                {
                  "user_previews": [
                    {
                      "user": { "id": 9001, "name": "青井", "account": "aoi", "profile_image_urls": {}, "is_followed": false },
                      "illusts": [],
                      "is_muted": false
                    }
                  ],
                  "next_url": null
                }
                """
            case "/v1/illust/detail":
                #expect(queryValue("illust_id") == "12345")
                body = """
                {
                  "illust": {
                    "id": 12345,
                    "title": "直达作品",
                    "image_urls": { "large": "https://i.pximg.net/c/600x1200/direct.jpg" },
                    "user": { "id": 9001, "name": "青井", "account": "aoi", "profile_image_urls": {} },
                    "tags": [{ "name": "星空", "translated_name": "星空" }],
                    "create_date": "2026-07-27T12:00:00+09:00",
                    "page_count": 1,
                    "meta_pages": [],
                    "is_bookmarked": false,
                    "is_muted": false
                  }
                }
                """
            case "/v1/illust/ranking":
                #expect(queryValue("mode") == "day_male")
                #expect(queryValue("date") == "2026-07-01")
                body = Self.sampleFeedJSON(id: 3003, title: "历史男性向榜首")
            default:
                body = "{}"
            }

            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(body.utf8))
        }

        let client = PixivAPIClient(
            session: session,
            tokenProvider: { "tok" },
            tokenRefresher: { "tok" }
        )

        let suggestions = try await client.searchAutocomplete(query: "初音")
        #expect(suggestions.count == 2)
        #expect(suggestions[0].displayName == "初音ミク · 初音未来")

        var options = PixivSearchOptions()
        options.target = .exactTag
        options.sort = .popular
        options.aiFilter = .excludeAI
        options.bookmarkThreshold = .thousand
        options.usesDateRange = true
        #expect(options.activeFilterCount == 5)

        let searchPage = try await client.search(query: "星空", options: options)
        #expect(searchPage.works.map(\.id) == [3001])

        let previewPage = try await client.searchPopularPreview(query: "星空", options: options)
        #expect(previewPage.works.map(\.id) == [3002])

        let userPage = try await client.searchUsers(query: "青井")
        #expect(userPage.users.map(\.id) == [9001])

        let detail = try await client.illustrationDetail(illustID: 12345)
        #expect(detail.title == "直达作品")

        let historicalRanking = try await client.ranking(period: .dayMale, date: "2026-07-01")
        #expect(historicalRanking.works.map(\.id) == [3003])
    }

    @Test("离线模式下自动补全、用户搜索与作品 ID 直达")
    @MainActor
    func offlineSearchEnhancements() async throws {
        let auth = AuthSession(credentialStore: InMemoryCredentialStore())
        let defaults = UserDefaults(suiteName: "Shizuku.M3Tests.\(UUID().uuidString)")!
        let library = Library(
            catalog: SampleCatalog(),
            auth: auth,
            api: PixivAPIClient(tokenProvider: { "" }, tokenRefresher: { "" }),
            defaults: defaults
        )

        let suggestions = await library.autocompleteTags(query: "星")
        #expect(suggestions.map(\.name).contains("星空"))

        let users = try await library.searchUsers(query: "青井")
        #expect(users.users.map(\.name) == ["青井"])

        let artwork = try await library.lookupArtwork(id: 101)
        #expect(artwork.title == "夏の彼方")

        await #expect(throws: PixivAPIError.self) {
            _ = try await library.lookupArtwork(id: 999999)
        }
    }

    private static func sampleFeedJSON(id: Int, title: String) -> String {
        """
        {
          "illusts": [
            {
              "id": \(id),
              "title": "\(title)",
              "image_urls": { "large": "https://i.pximg.net/c/600x1200/\(id).jpg" },
              "user": { "id": 9001, "name": "青井", "account": "aoi", "profile_image_urls": {} },
              "tags": [{ "name": "星空", "translated_name": "星空" }],
              "create_date": "2026-07-27T12:00:00+09:00",
              "page_count": 1,
              "meta_pages": [],
              "is_bookmarked": false,
              "is_muted": false
            }
          ],
          "next_url": null
        }
        """
    }
}
