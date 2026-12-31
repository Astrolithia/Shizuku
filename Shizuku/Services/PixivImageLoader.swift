import Foundation
import ImageIO
import os
import SwiftUI

struct ImageCacheStats: Hashable, Sendable {
    let memoryCount: Int
    let memoryBytes: Int
    let diskBytes: Int

    var totalBytes: Int {
        memoryBytes + diskBytes
    }
}

actor PixivImageLoader {
    private struct MemoryStore: @unchecked Sendable {
        var images: [URL: CGImage] = [:]
        var order: [URL] = []
    }

    private let session: URLSession
    private let memoryStore = OSAllocatedUnfairLock(initialState: MemoryStore())
    private var inFlight: [URL: Task<CGImage, Error>] = [:]
    private let maxEntries: Int

    init(session: URLSession? = nil, maxEntries: Int = 96) {
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.default
            configuration.urlCache = URLCache(
                memoryCapacity: 32 * 1024 * 1024,
                diskCapacity: 160 * 1024 * 1024,
                diskPath: "shizuku-image-cache"
            )
            configuration.requestCachePolicy = .returnCacheDataElseLoad
            self.session = URLSession(configuration: configuration)
        }
        self.maxEntries = maxEntries
    }

    nonisolated func cachedImageSync(for url: URL) -> CGImage? {
        memoryStore.withLock { $0.images[url] }
    }

    func cachedImage(for url: URL) -> CGImage? {
        cachedImageSync(for: url)
    }

    func image(for url: URL) async throws -> CGImage {
        if let cached = cachedImageSync(for: url) {
            return cached
        }
        if let running = inFlight[url] {
            return try await running.value
        }

        let session = self.session
        let task = Task<CGImage, Error> {
            let data = try await Self.fetchData(from: url, using: session)
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil)
            else {
                throw PixivAPIError.invalidImage
            }
            return cgImage
        }

        inFlight[url] = task
        defer { inFlight[url] = nil }

        let image = try await task.value
        store(image, for: url)
        return image
    }

    func rawData(for url: URL) async throws -> Data {
        try await Self.fetchData(from: url, using: session)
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

    func clearMemory() {
        memoryStore.withLock {
            $0.images.removeAll()
            $0.order.removeAll()
        }
    }

    func cacheStats() -> ImageCacheStats {
        let cache = session.configuration.urlCache
        let count = memoryStore.withLock { $0.images.count }
        return ImageCacheStats(
            memoryCount: count,
            memoryBytes: cache?.currentMemoryUsage ?? 0,
            diskBytes: cache?.currentDiskUsage ?? 0
        )
    }

    func clearAllCaches() {
        clearMemory()
        session.configuration.urlCache?.removeAllCachedResponses()
    }

    private func store(_ image: CGImage, for url: URL) {
        let limit = maxEntries
        memoryStore.withLock { state in
            if state.images[url] == nil {
                state.order.append(url)
                if state.order.count > limit, let evicted = state.order.first {
                    state.order.removeFirst()
                    state.images[evicted] = nil
                }
            }
            state.images[url] = image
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
