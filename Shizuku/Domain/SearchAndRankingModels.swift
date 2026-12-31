import Foundation

enum SearchMode: String, CaseIterable, Identifiable, Hashable, Sendable {
    case artworks
    case novels
    case users

    var id: String { rawValue }

    var title: String {
        switch self {
        case .artworks: "作品"
        case .novels: "小说"
        case .users: "画师"
        }
    }
}

enum PixivSearchTarget: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case partialTag = "partial_match_for_tags"
    case exactTag = "exact_match_for_tags"
    case titleAndCaption = "title_and_caption"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .partialTag: "标签部分匹配"
        case .exactTag: "标签完全匹配"
        case .titleAndCaption: "标题与简介"
        }
    }
}

enum PixivSearchSort: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case newest = "date_desc"
    case oldest = "date_asc"
    case popular = "popular_desc"
    case popularMale = "popular_male_desc"
    case popularFemale = "popular_female_desc"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .newest: "最新优先"
        case .oldest: "最早优先"
        case .popular: "热门优先"
        case .popularMale: "男性热门"
        case .popularFemale: "女性热门"
        }
    }

    var requiresPremium: Bool {
        switch self {
        case .newest, .oldest: false
        case .popular, .popularMale, .popularFemale: true
        }
    }
}

enum PixivSearchAIFilter: Int, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case all = 0
    case excludeAI = 1

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .all: "包含 AI 作品"
        case .excludeAI: "排除 AI 作品"
        }
    }
}

enum PixivSearchMediaFilter: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case all
    case illust
    case manga
    case ugoira

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "全部类型"
        case .illust: "仅插画"
        case .manga: "仅漫画"
        case .ugoira: "仅动图"
        }
    }

    func matches(_ work: Artwork) -> Bool {
        switch self {
        case .all: true
        case .illust: work.type == "illust"
        case .manga: work.type == "manga"
        case .ugoira: work.isUgoira
        }
    }
}

enum PixivBookmarkThreshold: Int, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case any = 0
    case hundred = 100
    case fiveHundred = 500
    case thousand = 1_000
    case fiveThousand = 5_000
    case tenThousand = 10_000

    var id: Int { rawValue }

    var title: String {
        self == .any ? "不限收藏" : "\(rawValue)+ 收藏"
    }
}

struct PixivSearchOptions: Hashable, Codable, Sendable {
    var target: PixivSearchTarget = .partialTag
    var sort: PixivSearchSort = .newest
    var aiFilter: PixivSearchAIFilter = .all
    var mediaFilter: PixivSearchMediaFilter = .all
    var bookmarkThreshold: PixivBookmarkThreshold = .any
    var usesDateRange = false
    var startDate = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
    var endDate = Date()
    var showPopularPreview = true

    var isDefault: Bool {
        target == .partialTag
            && sort == .newest
            && aiFilter == .all
            && mediaFilter == .all
            && bookmarkThreshold == .any
            && !usesDateRange
    }

    var activeFilterCount: Int {
        var count = 0
        if target != .partialTag { count += 1 }
        if sort != .newest { count += 1 }
        if aiFilter != .all { count += 1 }
        if mediaFilter != .all { count += 1 }
        if bookmarkThreshold != .any { count += 1 }
        if usesDateRange { count += 1 }
        return count
    }

    func effectiveWord(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard bookmarkThreshold != .any, !trimmed.isEmpty else { return trimmed }
        return "\(trimmed) \(bookmarkThreshold.rawValue)users入り"
    }

    func formattedDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    var startDateParam: String? {
        usesDateRange ? formattedDate(min(startDate, endDate)) : nil
    }

    var endDateParam: String? {
        usesDateRange ? formattedDate(max(startDate, endDate)) : nil
    }

    var cacheKey: String {
        [
            target.rawValue,
            sort.rawValue,
            String(aiFilter.rawValue),
            mediaFilter.rawValue,
            String(bookmarkThreshold.rawValue),
            startDateParam ?? "-",
            endDateParam ?? "-",
            showPopularPreview ? "p1" : "p0"
        ].joined(separator: "|")
    }
}

struct SearchSuggestion: Identifiable, Hashable, Sendable {
    let name: String
    let translatedName: String?

    var id: String { name }

    var displayName: String {
        if let translatedName, !translatedName.isEmpty, translatedName != name {
            return "\(name) · \(translatedName)"
        }
        return name
    }
}

enum DirectIDMatch: Hashable, Sendable {
    case artwork(Int)
    case artist(Int)
    case numeric(Int)
}

enum DirectIDParser {
    static func parse(_ raw: String) -> DirectIDMatch? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.allSatisfy(\.isNumber), let value = Int(trimmed), value > 0 {
            return .numeric(value)
        }

        if let url = URL(string: trimmed),
           let host = url.host()?.lowercased(),
           host.contains("pixiv.net") {
            let parts = url.pathComponents.filter { $0 != "/" }
            if let idx = parts.firstIndex(of: "artworks"),
               parts.indices.contains(idx + 1),
               let id = Int(parts[idx + 1]), id > 0 {
                return .artwork(id)
            }
            if let idx = parts.firstIndex(of: "users"),
               parts.indices.contains(idx + 1),
               let id = Int(parts[idx + 1]), id > 0 {
                return .artist(id)
            }
            if let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems {
                if let rawID = items.first(where: { $0.name == "illust_id" })?.value,
                   let id = Int(rawID), id > 0 {
                    return .artwork(id)
                }
                if let rawID = items.first(where: { $0.name == "id" })?.value,
                   let id = Int(rawID), id > 0 {
                    return .artist(id)
                }
            }
        }
        return nil
    }
}

struct RankingQueryKey: Hashable, Sendable {
    let period: RankingPeriod
    let dateKey: String?

    static func format(date: Date?) -> String? {
        guard let date else { return nil }
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    init(period: RankingPeriod, date: Date? = nil) {
        self.period = period
        self.dateKey = Self.format(date: date)
    }

    init(period: RankingPeriod, dateKey: String?) {
        self.period = period
        self.dateKey = dateKey
    }
}
