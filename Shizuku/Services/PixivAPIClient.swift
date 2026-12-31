import Foundation

protocol PixivServiceProtocol: Sendable {
    func recommended(kind: DiscoverFeedKind) async throws -> FeedPage
    func ranking(period: RankingPeriod) async throws -> FeedPage
    func followingFeed() async throws -> FeedPage
    func bookmarks(userID: Int) async throws -> FeedPage
    func related(to illustID: Int) async throws -> FeedPage
    func search(query: String) async throws -> FeedPage
    func trendingTags() async throws -> [TrendingTopic]
    func ugoiraMetadata(illustID: Int) async throws -> UgoiraMetadata
    func nextPage(url: URL) async throws -> FeedPage
    func setBookmark(illustID: Int, bookmarked: Bool) async throws
    func setFollow(userID: Int, followed: Bool) async throws
}

final class PixivAPIClient: PixivServiceProtocol, @unchecked Sendable {
    private let session: URLSession
    private let apiBaseURL: URL
    private let tokenProvider: @Sendable () async throws -> String
    private let tokenRefresher: @Sendable () async throws -> String
    private let decoder = JSONDecoder()

    init(
        session: URLSession = .shared,
        apiBaseURL: URL = PixivConfiguration.apiBaseURL,
        tokenProvider: @escaping @Sendable () async throws -> String,
        tokenRefresher: @escaping @Sendable () async throws -> String
    ) {
        self.session = session
        self.apiBaseURL = apiBaseURL
        self.tokenProvider = tokenProvider
        self.tokenRefresher = tokenRefresher
    }

    func recommended(kind: DiscoverFeedKind) async throws -> FeedPage {
        let response: PixivIllustrationFeedDTO = switch kind {
        case .recommended, .illustration, .spotlight:
            try await get(
                "/v1/illust/recommended",
                query: [
                    ("filter", "for_ios"),
                    ("include_ranking_label", "true"),
                    ("include_privacy_policy", "true")
                ]
            )
        case .manga:
            try await get(
                "/v1/manga/recommended",
                query: [
                    ("filter", "for_ios"),
                    ("include_ranking_label", "true")
                ]
            )
        case .latest:
            try await get(
                "/v1/illust/new",
                query: [
                    ("content_type", "illust"),
                    ("filter", "for_ios")
                ]
            )
        case .novel:
            PixivIllustrationFeedDTO.empty
        }
        return response.toFeedPage()
    }

    func ranking(period: RankingPeriod) async throws -> FeedPage {
        let response: PixivIllustrationFeedDTO = try await get(
            "/v1/illust/ranking",
            query: [
                ("filter", "for_ios"),
                ("mode", period.apiMode)
            ]
        )
        return response.toFeedPage()
    }

    func followingFeed() async throws -> FeedPage {
        let response: PixivIllustrationFeedDTO = try await get(
            "/v2/illust/follow",
            query: [("restrict", "all")]
        )
        return response.toFeedPage()
    }

    func bookmarks(userID: Int) async throws -> FeedPage {
        let response: PixivIllustrationFeedDTO = try await get(
            "/v1/user/bookmarks/illust",
            query: [
                ("user_id", String(userID)),
                ("restrict", "public")
            ]
        )
        return response.toFeedPage()
    }

    func related(to illustID: Int) async throws -> FeedPage {
        let response: PixivIllustrationFeedDTO = try await get(
            "/v2/illust/related",
            query: [
                ("filter", "for_ios"),
                ("illust_id", String(illustID))
            ]
        )
        return response.toFeedPage()
    }

    func search(query: String) async throws -> FeedPage {
        let response: PixivIllustrationFeedDTO = try await get(
            "/v1/search/illust",
            query: [
                ("filter", "for_ios"),
                ("merge_plain_keyword_results", "true"),
                ("search_target", "partial_match_for_tags"),
                ("sort", "date_desc"),
                ("word", query)
            ]
        )
        return response.toFeedPage()
    }

    func trendingTags() async throws -> [TrendingTopic] {
        let response: PixivTrendingTagsDTO = try await get(
            "/v1/trending-tags/illust",
            query: [("filter", "for_ios")]
        )
        return response.trendTags.compactMap { $0.toTrendingTopic() }
    }

    func ugoiraMetadata(illustID: Int) async throws -> UgoiraMetadata {
        let response: PixivUgoiraMetadataResponseDTO = try await get(
            "/v1/ugoira/metadata",
            query: [("illust_id", String(illustID))]
        )
        guard let metadata = response.ugoiraMetadata.toDomain() else {
            throw PixivAPIError.decoding("缺少动图帧或压缩包地址")
        }
        return metadata
    }

    func nextPage(url: URL) async throws -> FeedPage {
        let response: PixivIllustrationFeedDTO = try await get(url: url)
        return response.toFeedPage()
    }

    func setBookmark(illustID: Int, bookmarked: Bool) async throws {
        if bookmarked {
            try await post(
                "/v2/illust/bookmark/add",
                form: [("illust_id", String(illustID)), ("restrict", "public")]
            )
        } else {
            try await post(
                "/v1/illust/bookmark/delete",
                form: [("illust_id", String(illustID))]
            )
        }
    }

    func setFollow(userID: Int, followed: Bool) async throws {
        if followed {
            try await post(
                "/v1/user/follow/add",
                form: [("user_id", String(userID)), ("restrict", "public")]
            )
        } else {
            try await post(
                "/v1/user/follow/delete",
                form: [("user_id", String(userID))]
            )
        }
    }

    private func get<Response: Decodable>(
        _ path: String,
        query: [(String, String)]
    ) async throws -> Response {
        var components = URLComponents(
            url: apiBaseURL.appending(path: path),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        guard let url = components?.url else {
            throw PixivAPIError.invalidURL
        }
        return try await get(url: url)
    }

    private func get<Response: Decodable>(url: URL) async throws -> Response {
        let data = try await sendAuthorized { token in
            var request = URLRequest(url: url)
            for (header, value) in PixivConfiguration.standardHeaders(accessToken: token) {
                request.setValue(value, forHTTPHeaderField: header)
            }
            return request
        }
        do {
            return try decoder.decode(Response.self, from: data)
        } catch {
            throw PixivAPIError.decoding(error.localizedDescription)
        }
    }

    private func post(_ path: String, form: [(String, String)]) async throws {
        let url = apiBaseURL.appending(path: path)
        let body = PixivConfiguration.formEncodedBody(form)
        _ = try await sendAuthorized { token in
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.httpBody = body
            for (header, value) in PixivConfiguration.standardHeaders(accessToken: token) {
                request.setValue(value, forHTTPHeaderField: header)
            }
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            return request
        }
    }

    private func sendAuthorized(
        buildRequest: (String) -> URLRequest
    ) async throws -> Data {
        let token = try await tokenProvider()
        do {
            return try await perform(buildRequest(token))
        } catch let error as PixivAPIError where error.isAuthFailure {
            let refreshed = try await tokenRefresher()
            return try await perform(buildRequest(refreshed))
        }
    }

    private func perform(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        }
        guard let http = response as? HTTPURLResponse else {
            throw PixivAPIError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            let message = PixivAPIError.parseErrorMessage(from: data)
            if http.statusCode == 401 || (http.statusCode == 400 && message.localizedStandardContains("OAuth")) {
                throw PixivAPIError.unauthorized(message)
            }
            throw PixivAPIError.server(statusCode: http.statusCode, message: message)
        }
        return data
    }
}

private extension PixivIllustrationFeedDTO {
    static let empty = PixivIllustrationFeedDTO(illusts: [], nextURL: nil)

    init(illusts: [PixivIllustrationDTO], nextURL: URL?) {
        self.illusts = illusts
        self.nextURL = nextURL
    }
}
