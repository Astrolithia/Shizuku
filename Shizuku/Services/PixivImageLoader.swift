import Foundation
import ImageIO
import os
import SwiftUI
import UIKit

struct ImageCacheStats: Hashable, Sendable {
    let memoryCount: Int
    let memoryBytes: Int
    let diskBytes: Int

    var totalBytes: Int {
        memoryBytes + diskBytes
    }
}

actor PixivImageLoader {
    struct CacheKey: Hashable, Sendable {
        let url: URL
        let maxPixelSize: Int?
    }

    private struct CachedEntry: @unchecked Sendable {
        let image: CGImage
        let byteCost: Int
    }

    private struct MemoryStore: @unchecked Sendable {
        var entries: [CacheKey: CachedEntry] = [:]
        var order: [CacheKey] = []
        var totalBytes: Int = 0
    }

    private struct InFlightEntry {
        let task: Task<CGImage, Error>
        var waiters: Int
    }

    static let defaultMaxEntries = 96
    static let defaultMaxMemoryBytes = 64 * 1024 * 1024

    private let session: URLSession
    private let memoryStore = OSAllocatedUnfairLock(initialState: MemoryStore())
    private var inFlight: [CacheKey: InFlightEntry] = [:]
    private let maxEntries: Int
    private let maxMemoryBytes: Int
    private nonisolated(unsafe) var memoryWarningObserver: NSObjectProtocol?

    init(
        session: URLSession? = nil,
        maxEntries: Int = PixivImageLoader.defaultMaxEntries,
        maxMemoryBytes: Int = PixivImageLoader.defaultMaxMemoryBytes
    ) {
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.default
            configuration.urlCache = URLCache(
                memoryCapacity: 24 * 1024 * 1024,
                diskCapacity: 160 * 1024 * 1024,
                diskPath: "shizuku-image-cache"
            )
            configuration.requestCachePolicy = .returnCacheDataElseLoad
            self.session = URLSession(configuration: configuration)
        }
        self.maxEntries = max(1, maxEntries)
        self.maxMemoryBytes = max(1024, maxMemoryBytes)

        let store = self.memoryStore
        memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: nil
        ) { _ in
            store.withLock {
                $0.entries.removeAll()
                $0.order.removeAll()
                $0.totalBytes = 0
            }
        }
    }

    deinit {
        if let observer = memoryWarningObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    nonisolated func cachedImageSync(for url: URL, maxPixelSize: Int? = nil) -> CGImage? {
        let key = CacheKey(url: url, maxPixelSize: Self.normalizedPixelSize(maxPixelSize))
        return memoryStore.withLock { state in
            guard let entry = state.entries[key] else { return nil }
            if let idx = state.order.firstIndex(of: key), idx != state.order.count - 1 {
                state.order.remove(at: idx)
                state.order.append(key)
            }
            return entry.image
        }
    }

    func cachedImage(for url: URL, maxPixelSize: Int? = nil) -> CGImage? {
        cachedImageSync(for: url, maxPixelSize: maxPixelSize)
    }

    func image(for url: URL, maxPixelSize: Int? = nil) async throws -> CGImage {
        let normalizedPixelSize = Self.normalizedPixelSize(maxPixelSize)
        let key = CacheKey(url: url, maxPixelSize: normalizedPixelSize)
        if let cached = cachedImageSync(for: url, maxPixelSize: normalizedPixelSize) {
            return cached
        }

        let task: Task<CGImage, Error>
        if var running = inFlight[key] {
            running.waiters += 1
            inFlight[key] = running
            task = running.task
        } else {
            let session = self.session
            let created = Task<CGImage, Error> {
                let data = try await Self.fetchData(from: url, using: session)
                try Task.checkCancellation()
                return try Self.decodeImage(from: data, maxPixelSize: normalizedPixelSize)
            }
            inFlight[key] = InFlightEntry(task: created, waiters: 1)
            task = created
        }

        let image = try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            Task { await self.releaseWaiter(for: key) }
        }

        if let entry = inFlight[key], entry.task == task {
            inFlight[key] = nil
        }
        store(image, for: key)
        return image
    }

    func rawData(for url: URL) async throws -> Data {
        try await Self.fetchData(from: url, using: session)
    }

    func decodedMemoryBytes() -> Int {
        memoryStore.withLock { $0.totalBytes }
    }

    func clearMemory() {
        memoryStore.withLock {
            $0.entries.removeAll()
            $0.order.removeAll()
            $0.totalBytes = 0
        }
    }

    func cacheStats() -> ImageCacheStats {
        let cache = session.configuration.urlCache
        let snapshot = memoryStore.withLock { (count: $0.entries.count, decodedBytes: $0.totalBytes) }
        return ImageCacheStats(
            memoryCount: snapshot.count,
            memoryBytes: snapshot.decodedBytes + (cache?.currentMemoryUsage ?? 0),
            diskBytes: cache?.currentDiskUsage ?? 0
        )
    }

    func clearAllCaches() {
        clearMemory()
        for entry in inFlight.values {
            entry.task.cancel()
        }
        inFlight.removeAll()
        session.configuration.urlCache?.removeAllCachedResponses()
    }

    private func releaseWaiter(for key: CacheKey) {
        guard var entry = inFlight[key] else { return }
        entry.waiters -= 1
        if entry.waiters <= 0 {
            entry.task.cancel()
            inFlight[key] = nil
        } else {
            inFlight[key] = entry
        }
    }

    private static func normalizedPixelSize(_ raw: Int?) -> Int? {
        guard let raw, raw > 0 else { return nil }
        return raw
    }

    private static func decodeImage(from data: Data, maxPixelSize: Int?) throws -> CGImage {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            throw PixivAPIError.invalidImage
        }

        if let maxPixelSize {
            let thumbnailOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
            ]
            if let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) {
                return thumbnail
            }
        }

        let decodeOptions: [CFString: Any] = [
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cgImage = CGImageSourceCreateImageAtIndex(source, 0, decodeOptions as CFDictionary) else {
            throw PixivAPIError.invalidImage
        }
        return cgImage
    }

    private static func fetchData(from url: URL, using session: URLSession) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue(PixivConfiguration.imageReferer, forHTTPHeaderField: "Referer")
        request.setValue(PixivConfiguration.userAgent, forHTTPHeaderField: "User-Agent")

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        }

        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              !data.isEmpty
        else {
            throw PixivAPIError.invalidImage
        }
        return data
    }

    private static func estimatedByteCost(for image: CGImage) -> Int {
        let rowBytes = image.bytesPerRow > 0 ? image.bytesPerRow : image.width * 4
        return max(1, rowBytes * max(1, image.height))
    }

    private func store(_ image: CGImage, for key: CacheKey) {
        let entryLimit = maxEntries
        let byteLimit = maxMemoryBytes
        let cost = Self.estimatedByteCost(for: image)

        memoryStore.withLock { state in
            if let existing = state.entries[key] {
                state.totalBytes = max(0, state.totalBytes - existing.byteCost)
                if let idx = state.order.firstIndex(of: key) {
                    state.order.remove(at: idx)
                }
            }
            state.entries[key] = CachedEntry(image: image, byteCost: cost)
            state.order.append(key)
            state.totalBytes += cost

            while state.order.count > 1 && (state.order.count > entryLimit || state.totalBytes > byteLimit) {
                let evictedKey = state.order.removeFirst()
                if let removed = state.entries.removeValue(forKey: evictedKey) {
                    state.totalBytes = max(0, state.totalBytes - removed.byteCost)
                }
            }
        }
    }
}

private struct PixivImageLoaderKey: EnvironmentKey {
    static let defaultValue = PixivImageLoader()
}

extension EnvironmentValues {
    var pixivImageLoader: PixivImageLoader {
        get { self[PixivImageLoaderKey.self] }
        set { self[PixivImageLoaderKey.self] = newValue }
    }
}
