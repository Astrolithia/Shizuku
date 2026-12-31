import Foundation
import ImageIO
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
    private let session: URLSession
    private var memoryCache: [URL: CGImage] = [:]
    private var order: [URL] = []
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

    func cachedImage(for url: URL) -> CGImage? {
        memoryCache[url]
    }

    func image(for url: URL) async throws -> CGImage {
        if let cached = memoryCache[url] {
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
        memoryCache.removeAll()
        order.removeAll()
    }

    func cacheStats() -> ImageCacheStats {
        let cache = session.configuration.urlCache
        return ImageCacheStats(
            memoryCount: memoryCache.count,
            memoryBytes: cache?.currentMemoryUsage ?? 0,
            diskBytes: cache?.currentDiskUsage ?? 0
        )
    }

    func clearAllCaches() {
        memoryCache.removeAll()
        order.removeAll()
        session.configuration.urlCache?.removeAllCachedResponses()
    }

    private func store(_ image: CGImage, for url: URL) {
        if memoryCache[url] == nil {
            order.append(url)
            if order.count > maxEntries, let evicted = order.first {
                order.removeFirst()
                memoryCache[evicted] = nil
            }
        }
        memoryCache[url] = image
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
