import Foundation

struct SpotlightArticle: Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let category: String
    let subcategoryLabel: String
    let thumbnail: ArtworkMedia?
    let articleURL: URL
    let publishDate: String
    let summary: String?
    let sampleWorkIDs: [Int]

    var isOfflineSample: Bool {
        !sampleWorkIDs.isEmpty
    }

    init(
        id: Int,
        title: String,
        category: String = "illustration",
        subcategoryLabel: String = "特辑",
        thumbnail: ArtworkMedia?,
        articleURL: URL,
        publishDate: String,
        summary: String? = nil,
        sampleWorkIDs: [Int] = []
    ) {
        self.id = id
        self.title = title
        self.category = category
        self.subcategoryLabel = subcategoryLabel
        self.thumbnail = thumbnail
        self.articleURL = articleURL
        self.publishDate = publishDate
        self.summary = summary
        self.sampleWorkIDs = sampleWorkIDs
    }
}

struct SpotlightPage: Hashable, Sendable {
    let articles: [SpotlightArticle]
    let nextURL: URL?

    static let empty = SpotlightPage(articles: [], nextURL: nil)
}

struct RecommendedArtistsRoute: Hashable, Sendable {}

struct PixivSpotlightResponseDTO: Decodable, Sendable {
    let spotlightArticles: [PixivSpotlightArticleDTO]
    let nextURL: URL?

    enum CodingKeys: String, CodingKey {
        case spotlightArticles = "spotlight_articles"
        case nextURL = "next_url"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        spotlightArticles = try container.decodeIfPresent([PixivSpotlightArticleDTO].self, forKey: .spotlightArticles) ?? []
        if let rawNext = try container.decodeIfPresent(String.self, forKey: .nextURL), !rawNext.isEmpty {
            nextURL = URL(string: rawNext)
        } else {
            nextURL = nil
        }
    }

    func toSpotlightPage() -> SpotlightPage {
        SpotlightPage(
            articles: spotlightArticles.compactMap { $0.toDomain() },
            nextURL: nextURL
        )
    }
}

struct PixivSpotlightArticleDTO: Decodable, Sendable {
    let id: Int
    let title: String
    let pureTitle: String?
    let thumbnail: URL?
    let articleURL: URL?
    let publishDate: String
    let category: String
    let subcategoryLabel: String

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case pureTitle = "pure_title"
        case thumbnail
        case articleURL = "article_url"
        case publishDate = "publish_date"
        case category
        case subcategoryLabel = "subcategory_label"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? "Pixivision 特辑"
        pureTitle = try container.decodeIfPresent(String.self, forKey: .pureTitle)
        if let rawThumb = try container.decodeIfPresent(String.self, forKey: .thumbnail), !rawThumb.isEmpty {
            thumbnail = URL(string: rawThumb)
        } else {
            thumbnail = nil
        }
        if let rawArticle = try container.decodeIfPresent(String.self, forKey: .articleURL), !rawArticle.isEmpty {
            articleURL = URL(string: rawArticle)
        } else {
            articleURL = nil
        }
        publishDate = try container.decodeIfPresent(String.self, forKey: .publishDate) ?? ""
        category = try container.decodeIfPresent(String.self, forKey: .category) ?? "illustration"
        subcategoryLabel = try container.decodeIfPresent(String.self, forKey: .subcategoryLabel) ?? "特辑"
    }

    func toDomain() -> SpotlightArticle? {
        guard let articleURL else { return nil }
        let displayTitle = (pureTitle?.isEmpty == false ? pureTitle : nil) ?? title
        let thumbMedia = thumbnail.map { ArtworkMedia.remote(preview: $0, full: $0) }
        return SpotlightArticle(
            id: id,
            title: displayTitle,
            category: category,
            subcategoryLabel: subcategoryLabel.isEmpty ? "特辑" : subcategoryLabel,
            thumbnail: thumbMedia,
            articleURL: articleURL,
            publishDate: PixivDateFormatting.displayDate(from: publishDate)
        )
    }
}
