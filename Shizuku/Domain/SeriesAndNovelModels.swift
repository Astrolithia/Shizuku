import Foundation

struct MangaSeriesRoute: Hashable, Sendable {
    let id: Int
    let title: String?

    init(id: Int, title: String? = nil) {
        self.id = id
        self.title = title
    }
}

struct MangaWatchlistRoute: Hashable, Sendable {}

struct MangaSeriesDetail: Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let caption: String
    let cover: ArtworkMedia?
    let workCount: Int
    let createDate: String
    let author: ArtistRoute?
    var watchlistAdded: Bool
}

struct MangaSeriesPage: Hashable, Sendable {
    let detail: MangaSeriesDetail?
    let works: [Artwork]
    let nextURL: URL?

    static let empty = MangaSeriesPage(detail: nil, works: [], nextURL: nil)
}

struct MangaWatchlistItem: Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let latestContentID: Int
    let lastPublishedDate: String
    let publishedCount: Int
    let cover: ArtworkMedia?
    let authorName: String
    let authorID: Int?

    var seriesRoute: MangaSeriesRoute {
        MangaSeriesRoute(id: id, title: title)
    }
}

struct MangaWatchlistPage: Hashable, Sendable {
    let series: [MangaWatchlistItem]
    let nextURL: URL?

    static let empty = MangaWatchlistPage(series: [], nextURL: nil)
}

enum NovelFeedKind: String, CaseIterable, Identifiable, Hashable, Sendable {
    case recommended = "推荐"
    case rankingDay = "日榜"
    case rankingWeek = "周榜"
    case following = "关注"
    case bookmarks = "收藏"
    case latest = "新作"

    var id: String { rawValue }
}

struct NovelSeriesRoute: Hashable, Sendable {
    let id: Int
    let title: String?

    init(id: Int, title: String? = nil) {
        self.id = id
        self.title = title
    }
}

struct NovelItem: Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let caption: String
    let cover: ArtworkMedia?
    let authorName: String
    let authorID: Int?
    let authorAvatar: ArtworkMedia?
    let date: String
    let tags: [String]
    let textLength: Int
    let pageCount: Int
    let totalViews: Int
    let totalBookmarks: Int
    let xRestrict: Int
    let aiType: Int
    let series: ArtworkSeries?
    let initialBookmarked: Bool

    var isAIGenerated: Bool { aiType == 2 }
    var pixivWebURL: URL { URL(string: "https://www.pixiv.net/novel/show.php?id=\(id)")! }
    var authorRoute: ArtistRoute { ArtistRoute(id: authorID, name: authorName, avatar: authorAvatar) }
}

struct NovelPage: Hashable, Sendable {
    let novels: [NovelItem]
    let nextURL: URL?

    static let empty = NovelPage(novels: [], nextURL: nil)
}

enum NovelReaderError: LocalizedError, Sendable {
    case missingContent

    var errorDescription: String? {
        switch self {
        case .missingContent:
            "无法解析这篇小说的正文内容。"
        }
    }
}

struct NovelDocument: Hashable, Sendable {
    enum Block: Hashable, Sendable {
        case text(AttributedString)
        case chapter(String)
        case jump(page: Int)
        case image(url: URL?, artworkID: Int?)
    }

    let pages: [[Block]]
}

enum NovelReaderTheme: String, CaseIterable, Identifiable, Hashable, Sendable {
    case system = "随系统"
    case sepia = "暖纸"
    case dark = "暗夜"

    var id: String { rawValue }
}
