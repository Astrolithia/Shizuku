import Foundation

protocol PixivServiceProtocol: Sendable {
    func recommended(kind: DiscoverFeedKind) async throws -> FeedPage
    func ranking(period: RankingPeriod, date: String?) async throws -> FeedPage
    func followingFeed(scope: FollowingFeedScope) async throws -> FeedPage
    func bookmarks(userID: Int, visibility: PixivVisibility, tag: String?) async throws -> FeedPage
    func bookmarkDetail(illustID: Int) async throws -> BookmarkDetailInfo
    func bookmarkTags(userID: Int, visibility: PixivVisibility) async throws -> BookmarkTagPage
    func nextBookmarkTagsPage(url: URL) async throws -> BookmarkTagPage
    func related(to illustID: Int) async throws -> FeedPage
    func search(query: String, options: PixivSearchOptions) async throws -> FeedPage
    func searchPopularPreview(query: String, options: PixivSearchOptions) async throws -> FeedPage
    func searchAutocomplete(query: String) async throws -> [SearchSuggestion]
    func searchUsers(query: String) async throws -> UserPreviewPage
    func illustrationDetail(illustID: Int) async throws -> Artwork
    func spotlightArticles(category: String) async throws -> SpotlightPage
    func nextSpotlightArticlesPage(url: URL) async throws -> SpotlightPage
    func recommendedUsers() async throws -> UserPreviewPage
    func illustSeries(seriesID: Int) async throws -> MangaSeriesPage
    func nextIllustSeriesPage(url: URL) async throws -> MangaSeriesPage
    func mangaWatchlist() async throws -> MangaWatchlistPage
    func nextMangaWatchlistPage(url: URL) async throws -> MangaWatchlistPage
    func setMangaWatchlist(seriesID: Int, watching: Bool) async throws
    func novels(feed: NovelFeedKind, userID: Int?) async throws -> NovelPage
    func searchNovels(query: String) async throws -> NovelPage
    func novelSeries(seriesID: Int) async throws -> NovelPage
    func nextNovelsPage(url: URL) async throws -> NovelPage
    func novelDetail(novelID: Int) async throws -> NovelItem
    func novelDocument(novelID: Int) async throws -> NovelDocument
    func setNovelBookmark(novelID: Int, bookmarked: Bool) async throws
    func trendingTags() async throws -> [TrendingTopic]
    func ugoiraMetadata(illustID: Int) async throws -> UgoiraMetadata
    func userDetail(userID: Int) async throws -> ArtistProfile
    func userWorks(userID: Int, type: ArtistWorkType) async throws -> FeedPage
    func userConnections(userID: Int, kind: UserConnectionKind, visibility: PixivVisibility) async throws -> UserPreviewPage
    func nextUserConnectionsPage(url: URL) async throws -> UserPreviewPage
    func followDetail(userID: Int) async throws -> FollowDetailInfo
    func comments(illustID: Int) async throws -> CommentPage
    func commentReplies(commentID: Int) async throws -> CommentPage
    func nextCommentsPage(url: URL) async throws -> CommentPage
    func postComment(illustID: Int, comment: String, parentCommentID: Int?) async throws
    func nextPage(url: URL) async throws -> FeedPage
    func setBookmark(illustID: Int, bookmarked: Bool, visibility: PixivVisibility, tags: [String]) async throws
    func setFollow(userID: Int, followed: Bool, visibility: PixivVisibility) async throws
}

extension PixivServiceProtocol {
    func ranking(period: RankingPeriod) async throws -> FeedPage {
        try await ranking(period: period, date: nil)
    }

    func search(query: String) async throws -> FeedPage {
        try await search(query: query, options: PixivSearchOptions())
    }

    func followingFeed() async throws -> FeedPage {
        try await followingFeed(scope: .all)
    }

    func spotlightArticles() async throws -> SpotlightPage {
        try await spotlightArticles(category: "all")
    }

    func bookmarks(userID: Int) async throws -> FeedPage {
        try await bookmarks(userID: userID, visibility: .public, tag: nil)
    }

    func setBookmark(illustID: Int, bookmarked: Bool) async throws {
        try await setBookmark(illustID: illustID, bookmarked: bookmarked, visibility: .public, tags: [])
    }

    func setFollow(userID: Int, followed: Bool) async throws {
        try await setFollow(userID: userID, followed: followed, visibility: .public)
    }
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

    func ranking(period: RankingPeriod, date: String?) async throws -> FeedPage {
        var query: [(String, String)] = [
            ("filter", "for_ios"),
            ("mode", period.apiMode)
        ]
        if let date, !date.isEmpty {
            query.append(("date", date))
        }
        let response: PixivIllustrationFeedDTO = try await get(
            "/v1/illust/ranking",
            query: query
        )
        return response.toFeedPage()
    }

    func followingFeed(scope: FollowingFeedScope) async throws -> FeedPage {
        let response: PixivIllustrationFeedDTO = try await get(
            "/v2/illust/follow",
            query: [("restrict", scope.rawValue)]
        )
        return response.toFeedPage()
    }

    func bookmarks(userID: Int, visibility: PixivVisibility, tag: String?) async throws -> FeedPage {
        var query: [(String, String)] = [
            ("user_id", String(userID)),
            ("restrict", visibility.rawValue)
        ]
        if let trimmed = tag?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
            query.append(("tag", trimmed))
        }
        let response: PixivIllustrationFeedDTO = try await get(
            "/v1/user/bookmarks/illust",
            query: query
        )
        return response.toFeedPage()
    }

    func bookmarkDetail(illustID: Int) async throws -> BookmarkDetailInfo {
        let response: PixivBookmarkDetailResponseDTO = try await get(
            "/v2/illust/bookmark/detail",
            query: [("illust_id", String(illustID))]
        )
        return response.bookmarkDetail.toDomain()
    }

    func bookmarkTags(userID: Int, visibility: PixivVisibility) async throws -> BookmarkTagPage {
        let response: PixivBookmarkTagsResponseDTO = try await get(
            "/v1/user/bookmark-tags/illust",
            query: [
                ("user_id", String(userID)),
                ("restrict", visibility.rawValue)
            ]
        )
        return response.toBookmarkTagPage()
    }

    func nextBookmarkTagsPage(url: URL) async throws -> BookmarkTagPage {
        let response: PixivBookmarkTagsResponseDTO = try await get(url: url)
        return response.toBookmarkTagPage()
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

    func search(query: String, options: PixivSearchOptions) async throws -> FeedPage {
        var params: [(String, String)] = [
            ("filter", "for_ios"),
            ("include_translated_tag_results", "true"),
            ("merge_plain_keyword_results", "true"),
            ("search_target", options.target.rawValue),
            ("sort", options.sort.rawValue),
            ("search_ai_type", String(options.aiFilter.rawValue)),
            ("word", options.effectiveWord(query))
        ]
        if let start = options.startDateParam, let end = options.endDateParam {
            params.append(("start_date", start))
            params.append(("end_date", end))
        }
        let response: PixivIllustrationFeedDTO = try await get(
            "/v1/search/illust",
            query: params
        )
        return response.toFeedPage()
    }

    func searchPopularPreview(query: String, options: PixivSearchOptions) async throws -> FeedPage {
        let response: PixivIllustrationFeedDTO = try await get(
            "/v1/search/popular-preview/illust",
            query: [
                ("filter", "for_ios"),
                ("include_translated_tag_results", "true"),
                ("merge_plain_keyword_results", "true"),
                ("search_target", options.target.rawValue),
                ("word", options.effectiveWord(query))
            ]
        )
        return response.toFeedPage()
    }

    func searchAutocomplete(query: String) async throws -> [SearchSuggestion] {
        let response: PixivAutocompleteResponseDTO = try await get(
            "/v2/search/autocomplete",
            query: [
                ("merge_plain_keyword_results", "true"),
                ("word", query)
            ]
        )
        return response.tags.map { SearchSuggestion(name: $0.name, translatedName: $0.translatedName) }
    }

    func searchUsers(query: String) async throws -> UserPreviewPage {
        let response: PixivUserPreviewResponseDTO = try await get(
            "/v1/search/user",
            query: [
                ("filter", "for_ios"),
                ("word", query)
            ]
        )
        return response.toUserPreviewPage()
    }

    func illustrationDetail(illustID: Int) async throws -> Artwork {
        let response: PixivIllustrationDetailResponseDTO = try await get(
            "/v1/illust/detail",
            query: [
                ("filter", "for_ios"),
                ("illust_id", String(illustID))
            ]
        )
        guard let artwork = response.illust.toArtwork() else {
            throw PixivAPIError.decoding("该作品已被屏蔽或缺少有效图片信息")
        }
        return artwork
    }

    func spotlightArticles(category: String) async throws -> SpotlightPage {
        let response: PixivSpotlightResponseDTO = try await get(
            "/v1/spotlight/articles",
            query: [
                ("category", category),
                ("filter", "for_ios")
            ]
        )
        return response.toSpotlightPage()
    }

    func nextSpotlightArticlesPage(url: URL) async throws -> SpotlightPage {
        let response: PixivSpotlightResponseDTO = try await get(url: url)
        return response.toSpotlightPage()
    }

    func recommendedUsers() async throws -> UserPreviewPage {
        let response: PixivUserPreviewResponseDTO = try await get(
            "/v1/user/recommended",
            query: [("filter", "for_ios")]
        )
        return response.toUserPreviewPage()
    }

    func illustSeries(seriesID: Int) async throws -> MangaSeriesPage {
        let response: PixivIllustSeriesResponseDTO = try await get(
            "/v1/illust/series",
            query: [
                ("filter", "for_ios"),
                ("illust_series_id", String(seriesID))
            ]
        )
        return response.toMangaSeriesPage()
    }

    func nextIllustSeriesPage(url: URL) async throws -> MangaSeriesPage {
        let response: PixivIllustSeriesResponseDTO = try await get(url: url)
        return response.toMangaSeriesPage()
    }

    func mangaWatchlist() async throws -> MangaWatchlistPage {
        let response: PixivMangaWatchlistResponseDTO = try await get("/v1/watchlist/manga", query: [])
        return response.toWatchlistPage()
    }

    func nextMangaWatchlistPage(url: URL) async throws -> MangaWatchlistPage {
        let response: PixivMangaWatchlistResponseDTO = try await get(url: url)
        return response.toWatchlistPage()
    }

    func setMangaWatchlist(seriesID: Int, watching: Bool) async throws {
        let path = watching ? "/v1/watchlist/manga/add" : "/v1/watchlist/manga/delete"
        try await post(path, form: [("series_id", String(seriesID))])
    }

    func novels(feed: NovelFeedKind, userID: Int?) async throws -> NovelPage {
        let path: String
        var query: [(String, String)] = [("filter", "for_ios")]
        switch feed {
        case .recommended:
            path = "/v1/novel/recommended"
        case .rankingDay:
            path = "/v1/novel/ranking"
            query.append(("mode", "day"))
        case .rankingWeek:
            path = "/v1/novel/ranking"
            query.append(("mode", "week"))
        case .following:
            path = "/v1/novel/follow"
            query.append(("restrict", "all"))
        case .bookmarks:
            guard let userID else { throw PixivAPIError.authenticationRequired }
            path = "/v1/user/bookmarks/novel"
            query.append(("user_id", String(userID)))
            query.append(("restrict", "public"))
        case .latest:
            path = "/v1/novel/new"
        }
        let response: PixivNovelFeedResponseDTO = try await get(path, query: query)
        return response.toNovelPage()
    }

    func searchNovels(query: String) async throws -> NovelPage {
        let response: PixivNovelFeedResponseDTO = try await get(
            "/v1/search/novel",
            query: [
                ("filter", "for_ios"),
                ("word", query),
                ("search_target", "keyword"),
                ("sort", "date_desc"),
                ("merge_plain_keyword_results", "true")
            ]
        )
        return response.toNovelPage()
    }

    func novelSeries(seriesID: Int) async throws -> NovelPage {
        let response: PixivNovelFeedResponseDTO = try await get(
            "/v2/novel/series",
            query: [
                ("filter", "for_ios"),
                ("series_id", String(seriesID))
            ]
        )
        return response.toNovelPage()
    }

    func nextNovelsPage(url: URL) async throws -> NovelPage {
        let response: PixivNovelFeedResponseDTO = try await get(url: url)
        return response.toNovelPage()
    }

    func novelDetail(novelID: Int) async throws -> NovelItem {
        let response: PixivNovelDetailResponseDTO = try await get(
            "/v2/novel/detail",
            query: [("novel_id", String(novelID))]
        )
        guard let item = response.novel.toDomain() else {
            throw PixivAPIError.decoding("该小说已被屏蔽或无法访问")
        }
        return item
    }

    func novelDocument(novelID: Int) async throws -> NovelDocument {
        var components = URLComponents(
            url: apiBaseURL.appending(path: "/webview/v2/novel"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "id", value: String(novelID)),
            URLQueryItem(name: "viewer_version", value: "20221031_ai")
        ]
        guard let url = components?.url else {
            throw PixivAPIError.invalidURL
        }
        let data = try await sendAuthorized { token in
            var request = URLRequest(url: url)
            for (header, value) in PixivConfiguration.standardHeaders(accessToken: token) {
                request.setValue(value, forHTTPHeaderField: header)
            }
            return request
        }
        return try NovelDocumentParser.parse(htmlData: data)
    }

    func setNovelBookmark(novelID: Int, bookmarked: Bool) async throws {
        if bookmarked {
            try await post(
                "/v2/novel/bookmark/add",
                form: [("novel_id", String(novelID)), ("restrict", "public")]
            )
        } else {
            try await post(
                "/v1/novel/bookmark/delete",
                form: [("novel_id", String(novelID))]
            )
        }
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

    func userDetail(userID: Int) async throws -> ArtistProfile {
        let response: PixivUserDetailResponseDTO = try await get(
            "/v1/user/detail",
            query: [
                ("filter", "for_ios"),
                ("user_id", String(userID))
            ]
        )
        return response.toArtistProfile()
    }

    func userWorks(userID: Int, type: ArtistWorkType) async throws -> FeedPage {
        let response: PixivIllustrationFeedDTO = try await get(
            "/v1/user/illusts",
            query: [
                ("filter", "for_ios"),
                ("user_id", String(userID)),
                ("type", type.rawValue)
            ]
        )
        return response.toFeedPage()
    }

    func userConnections(
        userID: Int,
        kind: UserConnectionKind,
        visibility: PixivVisibility
    ) async throws -> UserPreviewPage {
        let path = kind == .following ? "/v1/user/following" : "/v1/user/follower"
        var query: [(String, String)] = [
            ("filter", "for_ios"),
            ("user_id", String(userID))
        ]
        if kind == .following {
            query.append(("restrict", visibility.rawValue))
        }
        let response: PixivUserPreviewResponseDTO = try await get(path, query: query)
        return response.toUserPreviewPage()
    }

    func nextUserConnectionsPage(url: URL) async throws -> UserPreviewPage {
        let response: PixivUserPreviewResponseDTO = try await get(url: url)
        return response.toUserPreviewPage()
    }

    func followDetail(userID: Int) async throws -> FollowDetailInfo {
        let response: PixivFollowDetailResponseDTO = try await get(
            "/v1/user/follow/detail",
            query: [("user_id", String(userID))]
        )
        return response.followDetail.toDomain()
    }

    func comments(illustID: Int) async throws -> CommentPage {
        let response: PixivCommentPageDTO = try await get(
            "/v3/illust/comments",
            query: [("illust_id", String(illustID))]
        )
        return response.toCommentPage()
    }

    func commentReplies(commentID: Int) async throws -> CommentPage {
        let response: PixivCommentPageDTO = try await get(
            "/v2/illust/comment/replies",
            query: [("comment_id", String(commentID))]
        )
        return response.toCommentPage()
    }

    func nextCommentsPage(url: URL) async throws -> CommentPage {
        let response: PixivCommentPageDTO = try await get(url: url)
        return response.toCommentPage()
    }

    func postComment(illustID: Int, comment: String, parentCommentID: Int?) async throws {
        var form: [(String, String)] = [
            ("illust_id", String(illustID)),
            ("comment", comment)
        ]
        if let parentCommentID {
            form.append(("parent_comment_id", String(parentCommentID)))
        }
        try await post("/v1/illust/comment/add", form: form)
    }

    func nextPage(url: URL) async throws -> FeedPage {
        let response: PixivIllustrationFeedDTO = try await get(url: url)
        return response.toFeedPage()
    }

    func setBookmark(
        illustID: Int,
        bookmarked: Bool,
        visibility: PixivVisibility,
        tags: [String]
    ) async throws {
        if bookmarked {
            var form: [(String, String)] = [
                ("illust_id", String(illustID)),
                ("restrict", visibility.rawValue)
            ]
            let normalized = tags
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if !normalized.isEmpty {
                form.append(("tags[]", normalized.joined(separator: " ")))
            }
            try await post("/v2/illust/bookmark/add", form: form)
        } else {
            try await post(
                "/v1/illust/bookmark/delete",
                form: [("illust_id", String(illustID))]
            )
        }
    }

    func setFollow(
        userID: Int,
        followed: Bool,
        visibility: PixivVisibility
    ) async throws {
        if followed {
            try await post(
                "/v1/user/follow/add",
                form: [("user_id", String(userID)), ("restrict", visibility.rawValue)]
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
