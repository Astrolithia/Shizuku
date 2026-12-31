import Foundation
import Testing
@testable import Shizuku

final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handlers: [String: @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)] = [:]

    static func makeSession(
        id: String = UUID().uuidString,
        handler: @escaping @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)
    ) -> URLSession {
        lock.withLock { handlers[id] = handler }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        config.httpAdditionalHeaders = ["X-Mock-Session-ID": id]
        return URLSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let id = request.value(forHTTPHeaderField: "X-Mock-Session-ID") ?? ""
        let handler = Self.lock.withLock { Self.handlers[id] }
        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

@Suite("Pixiv OAuth 与推荐/排行榜接口")
struct PixivAuthAndAPITests {
    private static let tokenJSON = """
    {
      "response": {
        "access_token": "acc_initial",
        "expires_in": 3600,
        "refresh_token": "ref_initial",
        "user": {
          "id": "424242",
          "name": "Shiro",
          "account": "shiro_dev",
          "mail_address": "shiro@example.com",
          "is_premium": false,
          "profile_image_urls": {
            "px_16x16": "https://i.pximg.net/user/16.jpg",
            "px_50x50": "https://i.pximg.net/user/50.jpg",
            "px_170x170": "https://i.pximg.net/user/170.jpg"
          }
        }
      }
    }
    """

    private static let feedJSON = """
    {
      "illusts": [
        {
          "id": 12345678,
          "title": "星夜の港",
          "image_urls": {
            "square_medium": "https://i.pximg.net/c/360x360/1.jpg",
            "medium": "https://i.pximg.net/c/540x540/1.jpg",
            "large": "https://i.pximg.net/c/600x1200/1.jpg"
          },
          "user": {
            "id": 9001,
            "name": "青井",
            "account": "aoi",
            "profile_image_urls": {
              "medium": "https://i.pximg.net/user/aoi.jpg"
            },
            "is_followed": true
          },
          "tags": [
            { "name": "星空", "translated_name": "星空" },
            { "name": "オリジナル", "translated_name": "原创" }
          ],
          "create_date": "2026-07-27T12:00:00+09:00",
          "page_count": 3,
          "meta_single_page": {},
          "meta_pages": [
            {
              "image_urls": {
                "square_medium": "https://i.pximg.net/c/360x360/1_p0.jpg",
                "medium": "https://i.pximg.net/c/540x540/1_p0.jpg",
                "large": "https://i.pximg.net/c/600x1200/1_p0.jpg",
                "original": "https://i.pximg.net/img-original/1_p0.png"
              }
            }
          ],
          "total_bookmarks": 2450,
          "is_bookmarked": true,
          "is_muted": false
        },
        {
          "id": 99999999,
          "title": "应被过滤的屏蔽作品",
          "image_urls": {
            "large": "https://i.pximg.net/c/600x1200/muted.jpg"
          },
          "user": {
            "id": 9002,
            "name": "Hidden",
            "account": "hidden",
            "profile_image_urls": {}
          },
          "tags": [],
          "create_date": "2026-07-27T12:00:00+09:00",
          "page_count": 1,
          "meta_pages": [],
          "total_bookmarks": 0,
          "is_bookmarked": false,
          "is_muted": true
        }
      ],
      "next_url": "https://app-api.pixiv.net/v1/illust/recommended?offset=30"
    }
    """

    @Test("OAuth 授权码换取令牌并写入凭证存储")
    @MainActor
    func authorizationCodeExchange() async throws {
        let session = MockURLProtocol.makeSession { request in
            #expect(request.url?.absoluteString == "https://oauth.secure.pixiv.net/auth/token")
            #expect(request.httpMethod == "POST")
            #expect(request.value(forHTTPHeaderField: "X-Client-Hash") != nil)
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(Self.tokenJSON.utf8))
        }

        let store = InMemoryCredentialStore()
        let auth = AuthSession(authService: PixivAuthService(session: session), credentialStore: store)
        try await auth.completeLogin(code: "auth_code_1", codeVerifier: "verifier_1")

        #expect(auth.isSignedIn)
        #expect(auth.account?.name == "Shiro")
        #expect(auth.userID == 424242)
        #expect(store.load()?.refreshToken == "ref_initial")
    }

    @Test("推荐接口解析真实结构并在 OAuth 失效时自动刷新重试")
    func recommendedFeedAndAutoRefreshRetry() async throws {
        let attemptBox = AttemptCounter()
        let session = MockURLProtocol.makeSession { request in
            let attempt = attemptBox.increment()
            let authHeader = request.value(forHTTPHeaderField: "Authorization")
            if attempt == 1 {
                #expect(authHeader == "Bearer expired_token")
                let body = #"{"error":{"message":"Error occurred at the OAuth process. invalid_grant"}}"#
                let response = HTTPURLResponse(url: request.url!, statusCode: 400, httpVersion: nil, headerFields: nil)!
                return (response, Data(body.utf8))
            }
            #expect(authHeader == "Bearer fresh_token")
            #expect(request.url?.path == "/v1/illust/recommended")
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(Self.feedJSON.utf8))
        }

        let client = PixivAPIClient(
            session: session,
            tokenProvider: { "expired_token" },
            tokenRefresher: { "fresh_token" }
        )

        let page = try await client.recommended(kind: .recommended)
        #expect(attemptBox.count == 2)
        #expect(page.works.count == 1)
        #expect(page.nextURL?.absoluteString == "https://app-api.pixiv.net/v1/illust/recommended?offset=30")

        let work = try #require(page.works.first)
        #expect(work.id == 12345678)
        #expect(work.title == "星夜の港")
        #expect(work.artist == "青井")
        #expect(work.artistID == 9001)
        #expect(work.pageCount == 3)
        #expect(work.totalBookmarks == 2450)
        #expect(work.initialBookmarked)
        #expect(work.initialFollowed)
        #expect(work.tags == ["星空", "原创"])
        #expect(work.media.fullURL?.absoluteString == "https://i.pximg.net/img-original/1_p0.png")
    }

    @Test("排行榜接口携带正确的 mode 参数")
    func rankingModeParameters() async throws {
        let recordedModes = RecordedStrings()
        let session = MockURLProtocol.makeSession { request in
            let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            if let mode = items.first(where: { $0.name == "mode" })?.value {
                recordedModes.append(mode)
            }
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(Self.feedJSON.utf8))
        }

        let client = PixivAPIClient(
            session: session,
            tokenProvider: { "valid_token" },
            tokenRefresher: { "valid_token" }
        )

        for period in RankingPeriod.allCases {
            let page = try await client.ranking(period: period)
            #expect(page.works.count == 1)
        }

        #expect(recordedModes.values == [
            "day", "week", "month", "day_male", "day_female",
            "week_rookie", "week_original", "day_ai",
            "day_r18", "week_r18", "day_male_r18", "day_female_r18", "day_r18_ai"
        ])
    }
}

private final class AttemptCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    var count: Int { lock.withLock { value } }

    func increment() -> Int {
        lock.withLock {
            value += 1
            return value
        }
    }
}

private final class RecordedStrings: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String] = []

    var values: [String] { lock.withLock { storage } }

    func append(_ value: String) {
        lock.withLock { storage.append(value) }
    }
}
