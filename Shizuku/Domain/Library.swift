import Foundation
import Observation

@MainActor @Observable
final class Library {
    let catalog: any ArtworkCatalog
    private let defaults: UserDefaults
    private(set) var bookmarks: Set<Int>
    private(set) var following: Set<String>
    private(set) var recent: [String]

    init(catalog: any ArtworkCatalog, defaults: UserDefaults = .standard) {
        self.catalog = catalog
        self.defaults = defaults
        bookmarks = Set(defaults.array(forKey: "demo.bookmarks") as? [Int] ?? [])
        following = Set(defaults.stringArray(forKey: "demo.following") ?? [])
        recent = defaults.stringArray(forKey: "demo.recent") ?? []
    }

    func toggleBookmark(_ work: Artwork) {
        if !bookmarks.insert(work.id).inserted { bookmarks.remove(work.id) }
        defaults.set(Array(bookmarks), forKey: "demo.bookmarks")
    }

    func toggleFollowing(_ artist: String) {
        if !following.insert(artist).inserted { following.remove(artist) }
        defaults.set(Array(following), forKey: "demo.following")
    }

    func remember(_ query: String) {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        recent = [term] + recent.filter { $0 != term }.prefix(7)
        defaults.set(recent, forKey: "demo.recent")
    }

    func clearRecent() {
        recent = []
        defaults.removeObject(forKey: "demo.recent")
    }
}
