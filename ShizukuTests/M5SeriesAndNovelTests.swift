import Foundation
import Testing
@testable import Shizuku

@Suite("M5 漫画系列与小说阅读器")
struct M5SeriesAndNovelTests {
    @Test("NovelDocumentParser 解析 webview HTML 中的分页、章节、注音、外链与插图")
    func novelDocumentHTMLParsing() throws {
        let html = """
        <!doctype html>
        <html>
        <head><title>Novel</title></head>
        <body>
        <script>
        window.__INITIAL__ = {
          novel: {
            "id": "888",
            "text": "[chapter:序章]\\n海面映出[[rb:雫>しずく]]与[[jumpuri:主页>https://example.com]]。\\n[uploadedimage:img1]\\n[pixivimage:101-1]\\n[newpage]\\n[jump:1]\\n第二页正文。",
            "images": {
              "img1": { "urls": { "1200x1200": "https://i.pximg.net/novel/u1.jpg" } }
            },
            "illusts": {
              "101-1": { "illust": { "images": { "medium": "https://i.pximg.net/novel/p101.jpg" } } }
            }
          }
        };
        </script>
        </body>
        </html>
        """

        let doc = try NovelDocumentParser.parse(htmlData: Data(html.utf8))
        #expect(doc.pages.count == 2)

        let page0 = doc.pages[0]
        #expect(page0.contains(.chapter("序章")))
        #expect(page0.contains(.image(url: URL(string: "https://i.pximg.net/novel/u1.jpg"), artworkID: nil)))
        #expect(page0.contains(.image(url: URL(string: "https://i.pximg.net/novel/p101.jpg"), artworkID: 101)))

        let textBlocks = page0.compactMap { block -> AttributedString? in
            if case let .text(attributed) = block { return attributed }
            return nil
        }
        let joinedText = textBlocks.map { String($0.characters) }.joined()
        #expect(joinedText.contains("雫（しずく）"))
        #expect(joinedText.contains("主页"))
        #expect(textBlocks.flatMap { $0.runs.compactMap(\.link) }.contains(URL(string: "https://example.com")!))

        let page1 = doc.pages[1]
        #expect(page1.contains(.jump(page: 1)))
    }

    @Test("漫画系列、追更列表与小说接口解码")
    func mangaSeriesWatchlistAndNovelEndpoints() async throws {
        let session = MockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let body: String
            switch path {
            case "/v1/illust/series":
                #expect(items.first(where: { $0.name == "illust_series_id" })?.value == "7001")
                body = """
                {
                  "illust_series_detail": {
                    "id": 7001,
                    "title": "盛夏海岸物语",
                    "caption": "海岸线连载",
                    "cover_image_urls": { "medium": "https://i.pximg.net/series/7001.jpg" },
                    "series_work_count": 3,
                    "create_date": "2026-07-27T12:00:00+09:00",
                    "user": { "id": 9001, "name": "青井", "account": "aoi", "profile_image_urls": {} },
                    "watchlist_added": true
                  },
                  "illusts": [
                    {
                      "id": 5001,
                      "title": "第1话",
                      "type": "manga",
                      "image_urls": { "large": "https://i.pximg.net/c/600x1200/5001.jpg" },
                      "user": { "id": 9001, "name": "青井", "account": "aoi", "profile_image_urls": {} },
                      "tags": [],
                      "create_date": "2026-07-27T12:00:00+09:00",
                      "page_count": 8,
                      "meta_pages": [],
                      "is_bookmarked": false,
                      "is_muted": false
                    }
                  ],
                  "next_url": null
                }
                """
            case "/v1/watchlist/manga":
                body = """
                {
                  "series": [
                    {
                      "id": 7001,
                      "title": "盛夏海岸物语",
                      "latest_content_id": 5001,
                      "last_published_content_datetime": "2026-07-27T12:00:00+09:00",
                      "published_content_count": 3,
                      "url": "https://i.pximg.net/series/7001.jpg",
                      "user": { "id": 9001, "name": "青井" }
                    }
                  ],
                  "next_url": null
                }
                """
            case "/v1/novel/recommended", "/v1/search/novel", "/v2/novel/series":
                body = """
                {
                  "novels": [
                    {
                      "id": 6001,
                      "title": "夏夜来信",
                      "caption": "盛夏短篇",
                      "image_urls": { "medium": "https://i.pximg.net/novel/6001.jpg" },
                      "user": { "id": 9001, "name": "青井", "account": "aoi", "profile_image_urls": {} },
                      "tags": [{ "name": "夏天", "translated_name": "夏天" }],
                      "create_date": "2026-07-27T12:00:00+09:00",
                      "text_length": 2400,
                      "page_count": 2,
                      "total_view": 1000,
                      "total_bookmarks": 220,
                      "x_restrict": 0,
                      "novel_ai_type": 1,
                      "series": { "id": 7101, "title": "潮汐来信" },
                      "is_bookmarked": true,
                      "is_muted": false,
                      "visible": true
                    }
                  ],
                  "next_url": null
                }
                """
            case "/webview/v2/novel":
                body = #"<script>novel: {"text":"[chapter:一]\\n正文测试"}</script>"#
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

        let series = try await client.illustSeries(seriesID: 7001)
        #expect(series.detail?.title == "盛夏海岸物语")
        #expect(series.detail?.watchlistAdded == true)
        #expect(series.works.map(\.id) == [5001])

        let watchlist = try await client.mangaWatchlist()
        #expect(watchlist.series.map(\.id) == [7001])
        #expect(watchlist.series[0].publishedCount == 3)

        let novelFeed = try await client.novels(feed: .recommended, userID: nil)
        #expect(novelFeed.novels.map(\.id) == [6001])
        #expect(novelFeed.novels[0].series?.title == "潮汐来信")

        let novelSearch = try await client.searchNovels(query: "夏夜")
        #expect(novelSearch.novels.count == 1)

        let novelSeries = try await client.novelSeries(seriesID: 7101)
        #expect(novelSeries.novels.count == 1)

        let doc = try await client.novelDocument(novelID: 6001)
        #expect(doc.pages.count == 1)
        #expect(doc.pages[0].contains(.chapter("一")))
    }

    @Test("离线模式下漫画追更切换、小说阅读进度保存与搜索闭环")
    @MainActor
    func offlineMangaWatchlistAndNovelReaderState() async throws {
        let auth = AuthSession(credentialStore: InMemoryCredentialStore())
        let defaults = UserDefaults(suiteName: "Shizuku.M5Tests.\(UUID().uuidString)")!
        let library = Library(
            catalog: SampleCatalog(),
            auth: auth,
            api: PixivAPIClient(tokenProvider: { "" }, tokenRefresher: { "" }),
            defaults: defaults
        )

        #expect(library.displayedMangaWatchlist.map(\.id) == [7001])
        try await library.setMangaWatchlist(seriesID: 7001, watching: false)
        #expect(library.displayedMangaWatchlist.isEmpty)
        try await library.setMangaWatchlist(seriesID: 7001, watching: true)
        #expect(library.displayedMangaWatchlist.map(\.id) == [7001])

        library.saveNovelPage(1, for: 8101)
        #expect(library.savedNovelPage(for: 8101) == 1)

        let search = try await library.searchNovels(term: "潮汐")
        #expect(search.novels.count == 2)

        let chapters = try await library.loadNovelSeries(seriesID: 7101)
        #expect(chapters.map(\.id) == [8101, 8102])
    }
}
