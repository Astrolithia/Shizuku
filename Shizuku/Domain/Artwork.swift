import Foundation

struct Artwork: Identifiable, Hashable {
    let id: Int
    let image: String
    let title: String
    let artist: String
    let date: String
    let tags: [String]

    func matches(_ query: String) -> Bool {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty || ([title, artist, String(id)] + tags).contains {
            $0.localizedStandardContains(term)
        }
    }
}

enum RankingPeriod: String, CaseIterable {
    case day = "日榜", week = "周榜", month = "月榜", newArtists = "新人榜", original = "原创榜"
}

protocol ArtworkCatalog {
    var works: [Artwork] { get }
    func ranking(for period: RankingPeriod) -> [Artwork]
}
