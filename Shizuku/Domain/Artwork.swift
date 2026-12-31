import Foundation

enum ArtworkMedia: Hashable, Codable, Sendable {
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

struct ArtworkSeries: Identifiable, Hashable, Codable, Sendable {
    let id: Int
    let title: String
}

struct UgoiraFrame: Hashable, Sendable {
    let file: String
    let delayMs: Int
}

struct UgoiraMetadata: Hashable, Sendable {
    let zipURL: URL
    let frames: [UgoiraFrame]
}

struct Artwork: Identifiable, Hashable, Codable, Sendable {
    let id: Int
    let media: ArtworkMedia
    let pages: [ArtworkMedia]
    let avatar: ArtworkMedia?
    let title: String
    let type: String
    let caption: String
    let artist: String
    let artistID: Int?
    let date: String
    let tags: [String]
    let pageCount: Int
    let width: Int
    let height: Int
    let totalViews: Int
    let totalBookmarks: Int
    let xRestrict: Int
    let aiType: Int
    let series: ArtworkSeries?
    let initialBookmarked: Bool
    let initialFollowed: Bool

    var isUgoira: Bool { type == "ugoira" }
    var isAIGenerated: Bool { aiType == 2 }
    var pixivWebURL: URL { URL(string: "https://www.pixiv.net/artworks/\(id)")! }

    var allPages: [ArtworkMedia] {
        pages.isEmpty ? [media] : pages
    }

    init(
        id: Int,
        media: ArtworkMedia,
        pages: [ArtworkMedia] = [],
        avatar: ArtworkMedia? = nil,
        title: String,
        type: String = "illust",
        caption: String = "",
        artist: String,
        artistID: Int? = nil,
        date: String,
        tags: [String],
        pageCount: Int = 1,
        width: Int = 0,
        height: Int = 0,
        totalViews: Int = 0,
        totalBookmarks: Int = 0,
        xRestrict: Int = 0,
        aiType: Int = 0,
        series: ArtworkSeries? = nil,
        initialBookmarked: Bool = false,
        initialFollowed: Bool = false
    ) {
        self.id = id
        self.media = media
        self.pages = pages.isEmpty ? [media] : pages
        self.avatar = avatar
        self.title = title
        self.type = type
        self.caption = caption
        self.artist = artist
        self.artistID = artistID
        self.date = date
        self.tags = tags
        self.pageCount = max(pageCount, self.pages.count)
        self.width = width
        self.height = height
        self.totalViews = totalViews
        self.totalBookmarks = totalBookmarks
        self.xRestrict = xRestrict
        self.aiType = aiType
        self.series = series
        self.initialBookmarked = initialBookmarked
        self.initialFollowed = initialFollowed
    }

    init(
        id: Int,
        image: String,
        extraImages: [String] = [],
        title: String,
        caption: String = "",
        artist: String,
        date: String,
        tags: [String],
        width: Int = 1200,
        height: Int = 1600,
        totalViews: Int = 0,
        totalBookmarks: Int = 0,
        series: ArtworkSeries? = nil
    ) {
        let all = ([image] + extraImages).map(ArtworkMedia.asset)
        self.init(
            id: id,
            media: .asset(image),
            pages: all,
            avatar: .asset(image),
            title: title,
            caption: caption,
            artist: artist,
            artistID: nil,
            date: date,
            tags: tags,
            pageCount: all.count,
            width: width,
            height: height,
            totalViews: totalViews,
            totalBookmarks: totalBookmarks,
            series: series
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
    case dayMale = "男性向"
    case dayFemale = "女性向"
    case newArtists = "新人榜"
    case original = "原创榜"
    case dayAI = "AI 日榜"
    case dayR18 = "R-18 日榜"
    case weekR18 = "R-18 周榜"
    case dayMaleR18 = "R-18 男性向"
    case dayFemaleR18 = "R-18 女性向"
    case dayR18AI = "R-18 AI"

    var id: String { rawValue }

    var isR18: Bool {
        switch self {
        case .dayR18, .weekR18, .dayMaleR18, .dayFemaleR18, .dayR18AI: true
        default: false
        }
    }

    static var standardCases: [RankingPeriod] {
        allCases.filter { !$0.isR18 }
    }

    static var r18Cases: [RankingPeriod] {
        allCases.filter(\.isR18)
    }

    var apiMode: String {
        switch self {
        case .day: "day"
        case .week: "week"
        case .month: "month"
        case .dayMale: "day_male"
        case .dayFemale: "day_female"
        case .newArtists: "week_rookie"
        case .original: "week_original"
        case .dayAI: "day_ai"
        case .dayR18: "day_r18"
        case .weekR18: "week_r18"
        case .dayMaleR18: "day_male_r18"
        case .dayFemaleR18: "day_female_r18"
        case .dayR18AI: "day_r18_ai"
        }
    }
}

protocol ArtworkCatalog: Sendable {
    var works: [Artwork] { get }
    func ranking(for period: RankingPeriod) -> [Artwork]
}
