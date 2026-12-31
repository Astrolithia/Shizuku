import Foundation
import Observation
import SwiftUI

enum AppAppearance: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case system = "跟随系统"
    case light = "浅色"
    case dark = "深色"

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum AppAccentColor: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case pink = "樱粉"
    case shizukuBlue = "雫蓝"
    case indigo = "靛青"
    case emerald = "翡翠"
    case amber = "琥珀"
    case violet = "紫罗兰"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .pink: .pink
        case .shizukuBlue: Color(red: 0.14, green: 0.56, blue: 0.96)
        case .indigo: .indigo
        case .emerald: .mint
        case .amber: .orange
        case .violet: .purple
        }
    }
}

enum ImageQualityPreset: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case dataSaver = "省流优先"
    case balanced = "标准画质"
    case original = "原图优先"

    var id: String { rawValue }

    var description: String {
        switch self {
        case .dataSaver: "详情页优先加载中等分辨率图，节省流量"
        case .balanced: "列表用缩略图，详情页渐进加载原图"
        case .original: "详情与全屏直接优先请求最高分辨率原图"
        }
    }
}

enum ContentDisplayPolicy: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case show = "显示"
    case blur = "模糊"
    case hide = "隐藏"

    var id: String { rawValue }
}

struct BlockedArtist: Identifiable, Codable, Hashable, Sendable {
    let artistID: Int?
    let name: String

    var id: String {
        if let artistID {
            return "id:\(artistID)"
        }
        return "name:\(name.lowercased())"
    }
}

enum ArtworkVisibilityDecision: Equatable, Sendable {
    case visible
    case blurred(reason: String)
    case hidden
}

@MainActor
@Observable
final class AppSettings {
    private let defaults: UserDefaults

    var appearance: AppAppearance {
        didSet { defaults.set(appearance.rawValue, forKey: Keys.appearance) }
    }

    var accentColor: AppAccentColor {
        didSet { defaults.set(accentColor.rawValue, forKey: Keys.accentColor) }
    }

    var imageQuality: ImageQualityPreset {
        didSet { defaults.set(imageQuality.rawValue, forKey: Keys.imageQuality) }
    }

    var r18Policy: ContentDisplayPolicy {
        didSet { defaults.set(r18Policy.rawValue, forKey: Keys.r18Policy) }
    }

    var r18GPolicy: ContentDisplayPolicy {
        didSet { defaults.set(r18GPolicy.rawValue, forKey: Keys.r18GPolicy) }
    }

    var aiPolicy: ContentDisplayPolicy {
        didSet { defaults.set(aiPolicy.rawValue, forKey: Keys.aiPolicy) }
    }

    private(set) var blockedTags: [String]
    private(set) var blockedArtists: [BlockedArtist]
    private(set) var blockedArtworkIDs: [Int]

    private enum Keys {
        static let appearance = "settings.appearance"
        static let accentColor = "settings.accentColor"
        static let imageQuality = "settings.imageQuality"
        static let r18Policy = "settings.filter.r18"
        static let r18GPolicy = "settings.filter.r18g"
        static let aiPolicy = "settings.filter.ai"
        static let blockedTags = "settings.block.tags"
        static let blockedArtists = "settings.block.artists"
        static let blockedArtworkIDs = "settings.block.artworks"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        appearance = defaults.string(forKey: Keys.appearance).flatMap(AppAppearance.init) ?? .system
        accentColor = defaults.string(forKey: Keys.accentColor).flatMap(AppAccentColor.init) ?? .pink
        imageQuality = defaults.string(forKey: Keys.imageQuality).flatMap(ImageQualityPreset.init) ?? .balanced
        r18Policy = defaults.string(forKey: Keys.r18Policy).flatMap(ContentDisplayPolicy.init) ?? .show
        r18GPolicy = defaults.string(forKey: Keys.r18GPolicy).flatMap(ContentDisplayPolicy.init) ?? .blur
        aiPolicy = defaults.string(forKey: Keys.aiPolicy).flatMap(ContentDisplayPolicy.init) ?? .show

        blockedTags = defaults.stringArray(forKey: Keys.blockedTags) ?? []
        if let raw = defaults.data(forKey: Keys.blockedArtists),
           let decoded = try? JSONDecoder().decode([BlockedArtist].self, from: raw) {
            blockedArtists = decoded
        } else {
            blockedArtists = []
        }
        blockedArtworkIDs = defaults.array(forKey: Keys.blockedArtworkIDs) as? [Int] ?? []
    }

    var totalBlockedRulesCount: Int {
        blockedTags.count + blockedArtists.count + blockedArtworkIDs.count
    }

    // MARK: - Evaluation

    func decision(for work: Artwork) -> ArtworkVisibilityDecision {
        if blockedArtworkIDs.contains(work.id) {
            return .hidden
        }
        if isArtistBlocked(id: work.artistID, name: work.artist) {
            return .hidden
        }
        if !blockedTags.isEmpty {
            let blockedLower = Set(blockedTags.map { $0.lowercased() })
            if work.tags.contains(where: { blockedLower.contains($0.lowercased()) }) {
                return .hidden
            }
        }

        var blurReasons: [String] = []
        if work.xRestrict == 2 {
            switch r18GPolicy {
            case .hide: return .hidden
            case .blur: blurReasons.append("R-18G")
            case .show: break
            }
        } else if work.xRestrict == 1 {
            switch r18Policy {
            case .hide: return .hidden
            case .blur: blurReasons.append("R-18")
            case .show: break
            }
        }

        if work.isAIGenerated {
            switch aiPolicy {
            case .hide: return .hidden
            case .blur: blurReasons.append("AI")
            case .show: break
            }
        }

        if !blurReasons.isEmpty {
            return .blurred(reason: blurReasons.joined(separator: " · "))
        }
        return .visible
    }

    func visibleWorks(from works: [Artwork]) -> [Artwork] {
        works.filter { decision(for: $0) != .hidden }
    }

    func blurReason(for work: Artwork) -> String? {
        if case let .blurred(reason) = decision(for: work) {
            return reason
        }
        return nil
    }

    var visibilityFilterKey: String {
        let artistsKey = blockedArtists
            .map { "\($0.artistID.map(String.init) ?? "-"):\($0.name.lowercased())" }
            .joined(separator: ",")
        let tagsKey = blockedTags.map { $0.lowercased() }.joined(separator: ",")
        let idsKey = blockedArtworkIDs.sorted().map(String.init).joined(separator: ",")
        return [
            r18Policy.rawValue,
            r18GPolicy.rawValue,
            aiPolicy.rawValue,
            tagsKey,
            artistsKey,
            idsKey
        ].joined(separator: "|")
    }

    // MARK: - Blocklist Mutations

    func addBlockedTag(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard !blockedTags.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) else { return }
        blockedTags.insert(trimmed, at: 0)
        defaults.set(blockedTags, forKey: Keys.blockedTags)
    }

    func removeBlockedTag(_ tag: String) {
        blockedTags.removeAll { $0.caseInsensitiveCompare(tag) == .orderedSame }
        defaults.set(blockedTags, forKey: Keys.blockedTags)
    }

    func blockArtist(id: Int?, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard !isArtistBlocked(id: id, name: trimmed) else { return }
        blockedArtists.insert(BlockedArtist(artistID: id, name: trimmed), at: 0)
        persistBlockedArtists()
    }

    func unblockArtist(_ artist: BlockedArtist) {
        blockedArtists.removeAll { $0.id == artist.id }
        persistBlockedArtists()
    }

    func isArtistBlocked(id: Int?, name: String) -> Bool {
        blockedArtists.contains { entry in
            if let id, let entryID = entry.artistID, id == entryID {
                return true
            }
            return entry.name.caseInsensitiveCompare(name) == .orderedSame
        }
    }

    func blockArtwork(id: Int) {
        guard !blockedArtworkIDs.contains(id) else { return }
        blockedArtworkIDs.insert(id, at: 0)
        defaults.set(blockedArtworkIDs, forKey: Keys.blockedArtworkIDs)
    }

    func unblockArtwork(id: Int) {
        blockedArtworkIDs.removeAll { $0 == id }
        defaults.set(blockedArtworkIDs, forKey: Keys.blockedArtworkIDs)
    }

    func clearAllBlockRules() {
        blockedTags = []
        blockedArtists = []
        blockedArtworkIDs = []
        defaults.removeObject(forKey: Keys.blockedTags)
        defaults.removeObject(forKey: Keys.blockedArtists)
        defaults.removeObject(forKey: Keys.blockedArtworkIDs)
    }

    private func persistBlockedArtists() {
        if let encoded = try? JSONEncoder().encode(blockedArtists) {
            defaults.set(encoded, forKey: Keys.blockedArtists)
        }
    }
}
