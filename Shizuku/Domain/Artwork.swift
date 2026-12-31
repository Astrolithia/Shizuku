import Foundation

enum ArtworkMedia: Hashable, Sendable {
    case asset(String)
    case remote(preview: URL, full: URL)

    var previewURL: URL? {
        switch self {
        case .asset: nil
        case let .remote(preview, _): preview
        }
    }

    var fullURL: URL? {
        switch self {
        case .asset: nil
        case let .remote(_, full): full
        }
    }
}

struct Artwork: Identifiable, Hashable, Sendable {
    let id: Int
    let media: ArtworkMedia
    let avatar: ArtworkMedia?
    let title: String
    let artist: String
    let artistID: Int?
    let date: String
    let tags: [String]
    let pageCount: Int
    let totalBookmarks: Int
    let initialBookmarked: Bool
    let initialFollowed: Bool

    init(
        id: Int,
        media: ArtworkMedia,
        avatar: ArtworkMedia? = nil,
        title: String,
        artist: String,
        artistID: Int? = nil,
        date: String,
        tags: [String],
        pageCount: Int = 1,
        totalBookmarks: Int = 0,
        initialBookmarked: Bool = false,
        initialFollowed: Bool = false
    ) {
        self.id = id
        self.media = media
        self.avatar = avatar
        self.title = title
        self.artist = artist
        self.artistID = artistID
        self.date = date
        self.tags = tags
        self.pageCount = pageCount
        self.totalBookmarks = totalBookmarks
        self.initialBookmarked = initialBookmarked
        self.initialFollowed = initialFollowed
    }

    init(
        id: Int,
        image: String,
        title: String,
        artist: String,
        date: String,
        tags: [String]
    ) {
        self.init(
            id: id,
            media: .asset(image),
            avatar: .asset(image),
            title: title,
            artist: artist,
            artistID: nil,
            date: date,
            tags: tags
        )
    }

    func matches(_ query: String) -> Bool {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty || ([title, artist, String(id)] + tags).contains {
            $0.localizedStandardContains(term)
        }
    }
}

struct FeedPage: Hashable, Sendable {
    let works: [Artwork]
    let nextURL: URL?

    static let empty = FeedPage(works: [], nextURL: nil)
}

struct TrendingTopic: Identifiable, Hashable, Sendable {
    let tag: String
    let displayName: String
    let media: ArtworkMedia

    var id: String { tag }
}

enum DiscoverFeedKind: String, CaseIterable, Identifiable, Sendable {
    case recommended = "推荐"
    case illustration = "插画"
    case manga = "漫画"
    case latest = "新作"
    case spotlight = "特辑"
    case novel = "小说"

    var id: String { rawValue }
}

enum RankingPeriod: String, CaseIterable, Identifiable, Sendable {
    case day = "日榜"
    case week = "周榜"
    case month = "月榜"
    case newArtists = "新人榜"
    case original = "原创榜"

    var id: String { rawValue }

    var apiMode: String {
        switch self {
        case .day: "day"
        case .week: "week"
        case .month: "month"
        case .newArtists: "week_rookie"
        case .original: "week_original"
        }
    }
}

protocol ArtworkCatalog: Sendable {
    var works: [Artwork] { get }
    func ranking(for period: RankingPeriod) -> [Artwork]
}
