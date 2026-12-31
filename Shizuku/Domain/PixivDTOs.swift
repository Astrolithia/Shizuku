import Foundation

struct PixivIllustrationFeedDTO: Decodable, Sendable {
    let illusts: [PixivIllustrationDTO]
    let nextURL: URL?

    enum CodingKeys: String, CodingKey {
        case illusts
        case nextURL = "next_url"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        illusts = try container.decodeIfPresent([PixivIllustrationDTO].self, forKey: .illusts) ?? []
        if let rawNext = try container.decodeIfPresent(String.self, forKey: .nextURL), !rawNext.isEmpty {
            nextURL = URL(string: rawNext)
        } else {
            nextURL = nil
        }
    }

    func toFeedPage() -> FeedPage {
        FeedPage(
            works: illusts.compactMap { $0.toArtwork() },
            nextURL: nextURL
        )
    }
}

struct PixivIllustrationDTO: Decodable, Sendable {
    let id: Int
    let title: String
    let type: String
    let caption: String
    let imageURLs: PixivImageURLsDTO
    let user: PixivUserDTO
    let tags: [PixivTagDTO]
    let createDate: String
    let pageCount: Int
    let width: Int
    let height: Int
    let xRestrict: Int
    let aiType: Int
    let series: PixivSeriesDTO?
    let metaSinglePage: PixivMetaSinglePageDTO?
    let metaPages: [PixivMetaPageDTO]
    let totalViews: Int
    let totalBookmarks: Int
    let isBookmarked: Bool
    let isMuted: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case type
        case caption
        case imageURLs = "image_urls"
        case user
        case tags
        case createDate = "create_date"
        case pageCount = "page_count"
        case width
        case height
        case xRestrict = "x_restrict"
        case aiType = "illust_ai_type"
        case series
        case metaSinglePage = "meta_single_page"
        case metaPages = "meta_pages"
        case totalViews = "total_view"
        case totalBookmarks = "total_bookmarks"
        case isBookmarked = "is_bookmarked"
        case isMuted = "is_muted"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? "未命名作品"
        type = try container.decodeIfPresent(String.self, forKey: .type) ?? "illust"
        caption = try container.decodeIfPresent(String.self, forKey: .caption) ?? ""
        imageURLs = try container.decodeIfPresent(PixivImageURLsDTO.self, forKey: .imageURLs) ?? .empty
        user = try container.decode(PixivUserDTO.self, forKey: .user)
        tags = try container.decodeIfPresent([PixivTagDTO].self, forKey: .tags) ?? []
        createDate = try container.decodeIfPresent(String.self, forKey: .createDate) ?? ""
        pageCount = try container.decodeIfPresent(Int.self, forKey: .pageCount) ?? 1
        width = try container.decodeIfPresent(Int.self, forKey: .width) ?? 0
        height = try container.decodeIfPresent(Int.self, forKey: .height) ?? 0
        xRestrict = try container.decodeIfPresent(Int.self, forKey: .xRestrict) ?? 0
        aiType = try container.decodeIfPresent(Int.self, forKey: .aiType) ?? 0
        series = try container.decodeIfPresent(PixivSeriesDTO.self, forKey: .series)
        metaSinglePage = try container.decodeIfPresent(PixivMetaSinglePageDTO.self, forKey: .metaSinglePage)
        metaPages = try container.decodeIfPresent([PixivMetaPageDTO].self, forKey: .metaPages) ?? []
        totalViews = try container.decodeIfPresent(Int.self, forKey: .totalViews) ?? 0
        totalBookmarks = try container.decodeIfPresent(Int.self, forKey: .totalBookmarks) ?? 0
        isBookmarked = try container.decodeIfPresent(Bool.self, forKey: .isBookmarked) ?? false
        isMuted = try container.decodeIfPresent(Bool.self, forKey: .isMuted) ?? false
    }

    func toArtwork() -> Artwork? {
        guard !isMuted else { return nil }
        guard let preview = imageURLs.large ?? imageURLs.medium ?? imageURLs.squareMedium else {
            return nil
        }

        let pages: [ArtworkMedia]
        if !metaPages.isEmpty {
            pages = metaPages.compactMap { page in
                guard let pagePreview = page.imageURLs.large ?? page.imageURLs.medium ?? page.imageURLs.squareMedium else {
                    return nil
                }
                let pageFull = page.imageURLs.original ?? page.imageURLs.large ?? pagePreview
                return .remote(preview: pagePreview, full: pageFull)
            }
        } else {
            let full = metaSinglePage?.originalImageURL ?? imageURLs.large ?? preview
            pages = [.remote(preview: preview, full: full)]
        }

        let primaryMedia = pages.first ?? .remote(preview: preview, full: metaSinglePage?.originalImageURL ?? preview)
        let avatarMedia: ArtworkMedia? = user.profileImageURLs.medium.map { .remote(preview: $0, full: $0) }
        let mappedSeries: ArtworkSeries? = series.flatMap { dto in
            guard let title = dto.title, !title.isEmpty else { return nil }
            return ArtworkSeries(id: dto.id, title: title)
        }

        return Artwork(
            id: id,
            media: primaryMedia,
            pages: pages,
            avatar: avatarMedia,
            title: title,
            type: type,
            caption: caption,
            artist: user.name,
            artistID: user.id,
            date: PixivDateFormatting.displayDate(from: createDate),
            tags: tags.map(\.displayName),
            pageCount: max(pageCount, pages.count),
            width: width,
            height: height,
            totalViews: totalViews,
            totalBookmarks: totalBookmarks,
            xRestrict: xRestrict,
            aiType: aiType,
            series: mappedSeries,
            initialBookmarked: isBookmarked,
            initialFollowed: user.isFollowed ?? false
        )
    }
}

struct PixivSeriesDTO: Decodable, Sendable {
    let id: Int
    let title: String?
}

struct PixivUgoiraMetadataResponseDTO: Decodable, Sendable {
    let ugoiraMetadata: PixivUgoiraMetadataDTO

    enum CodingKeys: String, CodingKey {
        case ugoiraMetadata = "ugoira_metadata"
    }
}

struct PixivUgoiraMetadataDTO: Decodable, Sendable {
    let zipURLs: PixivUgoiraZipURLsDTO
    let frames: [PixivUgoiraFrameDTO]

    enum CodingKeys: String, CodingKey {
        case zipURLs = "zip_urls"
        case frames
    }

    func toDomain() -> UgoiraMetadata? {
        guard let zipURL = zipURLs.medium else { return nil }
        let mappedFrames = frames.map { UgoiraFrame(file: $0.file, delayMs: max($0.delay, 16)) }
        guard !mappedFrames.isEmpty else { return nil }
        return UgoiraMetadata(zipURL: zipURL, frames: mappedFrames)
    }
}

struct PixivUgoiraZipURLsDTO: Decodable, Sendable {
    let medium: URL?
}

struct PixivUgoiraFrameDTO: Decodable, Sendable {
    let file: String
    let delay: Int
}

struct PixivUserDTO: Decodable, Sendable {
    let id: Int
    let name: String
    let account: String
    let profileImageURLs: PixivProfileImageURLsDTO
    let isFollowed: Bool?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case account
        case profileImageURLs = "profile_image_urls"
        case isFollowed = "is_followed"
    }
}

struct PixivProfileImageURLsDTO: Decodable, Sendable {
    let medium: URL?
}

struct PixivImageURLsDTO: Decodable, Sendable {
    let squareMedium: URL?
    let medium: URL?
    let large: URL?
    let original: URL?

    static let empty = PixivImageURLsDTO(squareMedium: nil, medium: nil, large: nil, original: nil)

    enum CodingKeys: String, CodingKey {
        case squareMedium = "square_medium"
        case medium
        case large
        case original
    }
}

struct PixivMetaSinglePageDTO: Decodable, Sendable {
    let originalImageURL: URL?

    enum CodingKeys: String, CodingKey {
        case originalImageURL = "original_image_url"
    }
}

struct PixivMetaPageDTO: Decodable, Sendable {
    let imageURLs: PixivImageURLsDTO

    enum CodingKeys: String, CodingKey {
        case imageURLs = "image_urls"
    }
}

struct PixivTagDTO: Decodable, Sendable {
    let name: String
    let translatedName: String?

    var displayName: String {
        if let translatedName, !translatedName.isEmpty {
            return translatedName
        }
        return name
    }

    enum CodingKeys: String, CodingKey {
        case name
        case translatedName = "translated_name"
    }
}

struct PixivTrendingTagsDTO: Decodable, Sendable {
    let trendTags: [PixivTrendingTagDTO]

    enum CodingKeys: String, CodingKey {
        case trendTags = "trend_tags"
    }
}

struct PixivAutocompleteResponseDTO: Decodable, Sendable {
    let tags: [PixivTagDTO]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tags = try container.decodeIfPresent([PixivTagDTO].self, forKey: .tags) ?? []
    }

    enum CodingKeys: String, CodingKey {
        case tags
    }
}

struct PixivIllustrationDetailResponseDTO: Decodable, Sendable {
    let illust: PixivIllustrationDTO
}

struct PixivTrendingTagDTO: Decodable, Sendable {
    let tag: String
    let translatedName: String?
    let illust: PixivIllustrationDTO

    enum CodingKeys: String, CodingKey {
        case tag
        case translatedName = "translated_name"
        case illust
    }

    func toTrendingTopic() -> TrendingTopic? {
        guard let preview = illust.imageURLs.medium ?? illust.imageURLs.squareMedium ?? illust.imageURLs.large else {
            return nil
        }
        let label = (translatedName?.isEmpty == false ? translatedName : nil) ?? tag
        return TrendingTopic(tag: tag, displayName: label, media: .remote(preview: preview, full: preview))
    }
}

enum PixivDateFormatting {
    static func displayDate(from isoString: String) -> String {
        guard !isoString.isEmpty else { return "" }
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withColonSeparatorInTimeZone]
        if let date = parser.date(from: isoString) {
            return format(date)
        }
        parser.formatOptions = [.withInternetDateTime]
        if let date = parser.date(from: isoString) {
            return format(date)
        }
        return String(isoString.prefix(10))
    }

    private static func format(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_Hans_CN")
        formatter.dateFormat = "M 月 d 日"
        return formatter.string(from: date)
    }
}
