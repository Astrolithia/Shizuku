import Foundation

struct PixivIllustSeriesResponseDTO: Decodable, Sendable {
    let detail: PixivIllustSeriesDetailDTO?
    let firstIllust: PixivIllustrationDTO?
    let illusts: [PixivIllustrationDTO]
    let nextURL: URL?

    enum CodingKeys: String, CodingKey {
        case detail = "illust_series_detail"
        case firstIllust = "illust_series_first_illust"
        case illusts
        case nextURL = "next_url"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        detail = try container.decodeIfPresent(PixivIllustSeriesDetailDTO.self, forKey: .detail)
        firstIllust = try container.decodeIfPresent(PixivIllustrationDTO.self, forKey: .firstIllust)
        illusts = try container.decodeIfPresent([PixivIllustrationDTO].self, forKey: .illusts) ?? []
        if let rawNext = try container.decodeIfPresent(String.self, forKey: .nextURL), !rawNext.isEmpty {
            nextURL = URL(string: rawNext)
        } else {
            nextURL = nil
        }
    }

    func toMangaSeriesPage() -> MangaSeriesPage {
        var mapped = illusts.compactMap { $0.toArtwork() }
        if let first = firstIllust?.toArtwork(), !mapped.contains(where: { $0.id == first.id }) {
            mapped.append(first)
        }
        return MangaSeriesPage(
            detail: detail?.toDomain(),
            works: mapped,
            nextURL: nextURL
        )
    }
}

struct PixivIllustSeriesDetailDTO: Decodable, Sendable {
    let id: Int
    let title: String
    let caption: String
    let coverImageURLs: PixivSeriesCoverDTO?
    let seriesWorkCount: Int
    let createDate: String
    let user: PixivUserDTO?
    let watchlistAdded: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case caption
        case coverImageURLs = "cover_image_urls"
        case seriesWorkCount = "series_work_count"
        case createDate = "create_date"
        case user
        case watchlistAdded = "watchlist_added"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? "未命名系列"
        caption = try container.decodeIfPresent(String.self, forKey: .caption) ?? ""
        coverImageURLs = try container.decodeIfPresent(PixivSeriesCoverDTO.self, forKey: .coverImageURLs)
        seriesWorkCount = try container.decodeIfPresent(Int.self, forKey: .seriesWorkCount) ?? 0
        createDate = try container.decodeIfPresent(String.self, forKey: .createDate) ?? ""
        user = try container.decodeIfPresent(PixivUserDTO.self, forKey: .user)
        watchlistAdded = try container.decodeIfPresent(Bool.self, forKey: .watchlistAdded) ?? false
    }

    func toDomain() -> MangaSeriesDetail {
        let cover = coverImageURLs?.medium.map { ArtworkMedia.remote(preview: $0, full: $0) }
        let authorRoute: ArtistRoute? = user.map { dto in
            let avatar = dto.profileImageURLs.medium.map { ArtworkMedia.remote(preview: $0, full: $0) }
            return ArtistRoute(id: dto.id, name: dto.name, avatar: avatar)
        }
        return MangaSeriesDetail(
            id: id,
            title: title,
            caption: caption,
            cover: cover,
            workCount: seriesWorkCount,
            createDate: PixivDateFormatting.displayDate(from: createDate),
            author: authorRoute,
            watchlistAdded: watchlistAdded
        )
    }
}

struct PixivSeriesCoverDTO: Decodable, Sendable {
    let medium: URL?
}

struct PixivMangaWatchlistResponseDTO: Decodable, Sendable {
    let series: [PixivMangaWatchlistItemDTO]
    let nextURL: URL?

    enum CodingKeys: String, CodingKey {
        case series
        case nextURL = "next_url"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        series = try container.decodeIfPresent([PixivMangaWatchlistItemDTO].self, forKey: .series) ?? []
        if let rawNext = try container.decodeIfPresent(String.self, forKey: .nextURL), !rawNext.isEmpty {
            nextURL = URL(string: rawNext)
        } else {
            nextURL = nil
        }
    }

    func toWatchlistPage() -> MangaWatchlistPage {
        MangaWatchlistPage(
            series: series.map { $0.toDomain() },
            nextURL: nextURL
        )
    }
}

struct PixivMangaWatchlistItemDTO: Decodable, Sendable {
    let id: Int
    let title: String
    let latestContentID: Int
    let lastPublishedDate: String
    let publishedContentCount: Int
    let coverURL: URL?
    let user: PixivWatchlistUserDTO?

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case latestContentID = "latest_content_id"
        case lastPublishedDate = "last_published_content_datetime"
        case publishedContentCount = "published_content_count"
        case coverURL = "url"
        case user
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? "未命名系列"
        latestContentID = try container.decodeIfPresent(Int.self, forKey: .latestContentID) ?? 0
        lastPublishedDate = try container.decodeIfPresent(String.self, forKey: .lastPublishedDate) ?? ""
        publishedContentCount = try container.decodeIfPresent(Int.self, forKey: .publishedContentCount) ?? 0
        if let raw = try container.decodeIfPresent(String.self, forKey: .coverURL), !raw.isEmpty {
            coverURL = URL(string: raw)
        } else {
            coverURL = nil
        }
        user = try container.decodeIfPresent(PixivWatchlistUserDTO.self, forKey: .user)
    }

    func toDomain() -> MangaWatchlistItem {
        MangaWatchlistItem(
            id: id,
            title: title,
            latestContentID: latestContentID,
            lastPublishedDate: PixivDateFormatting.displayDate(from: lastPublishedDate),
            publishedCount: publishedContentCount,
            cover: coverURL.map { .remote(preview: $0, full: $0) },
            authorName: user?.name ?? "未知画师",
            authorID: user?.id
        )
    }
}

struct PixivWatchlistUserDTO: Decodable, Sendable {
    let id: Int
    let name: String?
}

struct PixivNovelFeedResponseDTO: Decodable, Sendable {
    let novels: [PixivNovelDTO]
    let nextURL: URL?

    enum CodingKeys: String, CodingKey {
        case novels
        case nextURL = "next_url"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        novels = try container.decodeIfPresent([PixivNovelDTO].self, forKey: .novels) ?? []
        if let rawNext = try container.decodeIfPresent(String.self, forKey: .nextURL), !rawNext.isEmpty {
            nextURL = URL(string: rawNext)
        } else {
            nextURL = nil
        }
    }

    func toNovelPage() -> NovelPage {
        NovelPage(
            novels: novels.compactMap { $0.toDomain() },
            nextURL: nextURL
        )
    }
}

struct PixivNovelDetailResponseDTO: Decodable, Sendable {
    let novel: PixivNovelDTO
}

struct PixivNovelDTO: Decodable, Sendable {
    let id: Int
    let title: String
    let caption: String
    let imageURLs: PixivImageURLsDTO
    let user: PixivUserDTO
    let tags: [PixivTagDTO]
    let createDate: String
    let textLength: Int
    let pageCount: Int
    let totalViews: Int
    let totalBookmarks: Int
    let xRestrict: Int
    let aiType: Int
    let series: PixivNovelSeriesDTO?
    let isBookmarked: Bool
    let isMuted: Bool
    let visible: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case caption
        case imageURLs = "image_urls"
        case user
        case tags
        case createDate = "create_date"
        case textLength = "text_length"
        case pageCount = "page_count"
        case totalViews = "total_view"
        case totalBookmarks = "total_bookmarks"
        case xRestrict = "x_restrict"
        case aiType = "novel_ai_type"
        case series
        case isBookmarked = "is_bookmarked"
        case isMuted = "is_muted"
        case visible
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? "未命名小说"
        caption = try container.decodeIfPresent(String.self, forKey: .caption) ?? ""
        imageURLs = try container.decodeIfPresent(PixivImageURLsDTO.self, forKey: .imageURLs) ?? .empty
        user = try container.decode(PixivUserDTO.self, forKey: .user)
        tags = try container.decodeIfPresent([PixivTagDTO].self, forKey: .tags) ?? []
        createDate = try container.decodeIfPresent(String.self, forKey: .createDate) ?? ""
        textLength = try container.decodeIfPresent(Int.self, forKey: .textLength) ?? 0
        pageCount = try container.decodeIfPresent(Int.self, forKey: .pageCount) ?? 1
        totalViews = try container.decodeIfPresent(Int.self, forKey: .totalViews) ?? 0
        totalBookmarks = try container.decodeIfPresent(Int.self, forKey: .totalBookmarks) ?? 0
        xRestrict = try container.decodeIfPresent(Int.self, forKey: .xRestrict) ?? 0
        aiType = try container.decodeIfPresent(Int.self, forKey: .aiType) ?? 0
        series = try container.decodeIfPresent(PixivNovelSeriesDTO.self, forKey: .series)
        isBookmarked = try container.decodeIfPresent(Bool.self, forKey: .isBookmarked) ?? false
        isMuted = try container.decodeIfPresent(Bool.self, forKey: .isMuted) ?? false
        visible = try container.decodeIfPresent(Bool.self, forKey: .visible) ?? true
    }

    func toDomain() -> NovelItem? {
        guard !isMuted && visible else { return nil }
        let cover = (imageURLs.large ?? imageURLs.medium ?? imageURLs.squareMedium)
            .map { ArtworkMedia.remote(preview: $0, full: imageURLs.original ?? imageURLs.large ?? $0) }
        let avatar = user.profileImageURLs.medium.map { ArtworkMedia.remote(preview: $0, full: $0) }
        let mappedSeries: ArtworkSeries? = series.flatMap { dto in
            guard let id = dto.id, let title = dto.title, !title.isEmpty else { return nil }
            return ArtworkSeries(id: id, title: title)
        }
        return NovelItem(
            id: id,
            title: title,
            caption: caption,
            cover: cover,
            authorName: user.name,
            authorID: user.id,
            authorAvatar: avatar,
            date: PixivDateFormatting.displayDate(from: createDate),
            tags: tags.map(\.displayName),
            textLength: textLength,
            pageCount: max(pageCount, 1),
            totalViews: totalViews,
            totalBookmarks: totalBookmarks,
            xRestrict: xRestrict,
            aiType: aiType,
            series: mappedSeries,
            initialBookmarked: isBookmarked
        )
    }
}

struct PixivNovelSeriesDTO: Decodable, Sendable {
    let id: Int?
    let title: String?
}
