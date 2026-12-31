import Foundation
import os

struct CachedFeedSnapshot: Codable, Equatable, Sendable {
    let works: [Artwork]
    let nextURL: URL?
    let savedAt: Date
}

protocol FeedSnapshotCaching: Sendable {
    func load(namespace: String, key: String) -> CachedFeedSnapshot?
    func save(_ snapshot: CachedFeedSnapshot, namespace: String, key: String)
    func clear(namespace: String)
    func clearAll()
}

final class InMemoryFeedSnapshotCache: FeedSnapshotCaching {
    private let storage = OSAllocatedUnfairLock(initialState: [String: [String: CachedFeedSnapshot]]())

    func load(namespace: String, key: String) -> CachedFeedSnapshot? {
        storage.withLock { $0[namespace]?[key] }
    }

    func save(_ snapshot: CachedFeedSnapshot, namespace: String, key: String) {
        storage.withLock { state in
            var bucket = state[namespace] ?? [:]
            bucket[key] = snapshot
            state[namespace] = bucket
        }
    }

    func clear(namespace: String) {
        storage.withLock { _ = $0.removeValue(forKey: namespace) }
    }

    func clearAll() {
        storage.withLock { $0.removeAll() }
    }
}

final class DiskFeedSnapshotCache: FeedSnapshotCaching {
    private let baseDirectory: URL
    private let maxWorksPerSnapshot: Int
    private let lock = OSAllocatedUnfairLock()

    init(
        baseDirectory: URL? = nil,
        maxWorksPerSnapshot: Int = 60
    ) {
        if let baseDirectory {
            self.baseDirectory = baseDirectory
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.baseDirectory = caches.appendingPathComponent("ShizukuFeedCache", isDirectory: true)
        }
        self.maxWorksPerSnapshot = max(1, maxWorksPerSnapshot)
    }

    func load(namespace: String, key: String) -> CachedFeedSnapshot? {
        lock.withLock {
            let fileURL = fileURL(namespace: namespace, key: key)
            guard let data = try? Data(contentsOf: fileURL) else { return nil }
            return try? JSONDecoder().decode(CachedFeedSnapshot.self, from: data)
        }
    }

    func save(_ snapshot: CachedFeedSnapshot, namespace: String, key: String) {
        let trimmed = CachedFeedSnapshot(
            works: Array(snapshot.works.prefix(maxWorksPerSnapshot)),
            nextURL: snapshot.nextURL,
            savedAt: snapshot.savedAt
        )
        lock.withLock {
            let fileURL = fileURL(namespace: namespace, key: key)
            let dirURL = fileURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            guard let data = try? JSONEncoder().encode(trimmed) else { return }
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    func clear(namespace: String) {
        lock.withLock {
            let dir = baseDirectory.appendingPathComponent(sanitize(namespace), isDirectory: true)
            try? FileManager.default.removeItem(at: dir)
        }
    }

    func clearAll() {
        lock.withLock {
            try? FileManager.default.removeItem(at: baseDirectory)
        }
    }

    private func fileURL(namespace: String, key: String) -> URL {
        baseDirectory
            .appendingPathComponent(sanitize(namespace), isDirectory: true)
            .appendingPathComponent("\(sanitize(key)).json", isDirectory: false)
    }

    private func sanitize(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let mapped = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let result = String(mapped)
        return result.isEmpty ? "default" : result
    }
}
