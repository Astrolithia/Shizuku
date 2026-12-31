import CoreGraphics
import Foundation
import ImageIO
import os
import Testing
import UniformTypeIdentifiers
@testable import Shizuku

@Suite("瀑布流稳定性、尺寸保护与图片内存控制")
struct WaterfallStabilityTests {
    private static func makeWork(id: Int, width: Int, height: Int) -> Artwork {
        Artwork(
            id: id,
            image: "midsummer",
            title: "作品 \(id)",
            artist: "画师 \(id)",
            date: "2026-07-27",
            tags: ["测试"],
            width: width,
            height: height
        )
    }

    @Test("横竖、极端长图/横图与缺失尺寸均正确夹紧且不失真")
    func aspectRatioClampingHandlesExtremeAndMissingSizes() {
        // 缺失或非法尺寸回退 0.75
        #expect(ArtworkWaterfall.clampedAspectRatio(width: 0, height: 0) == 0.75)
        #expect(ArtworkWaterfall.clampedAspectRatio(width: -200, height: 800) == 0.75)
        #expect(ArtworkWaterfall.clampedAspectRatio(width: 800, height: 0) == 0.75)

        // 极端超长图与极端横图被夹紧到安全区间 [0.45, 2.0]
        #expect(ArtworkWaterfall.clampedAspectRatio(width: 600, height: 12000) == ArtworkWaterfall.minAspectRatio)
        #expect(ArtworkWaterfall.clampedAspectRatio(width: 4000, height: 300) == ArtworkWaterfall.maxAspectRatio)

        // 常见竖图、方图、横图保持原比例
        #expect(abs(ArtworkWaterfall.clampedAspectRatio(width: 1200, height: 1600) - 0.75) < 0.0001)
        #expect(abs(ArtworkWaterfall.clampedAspectRatio(width: 1200, height: 1200) - 1.0) < 0.0001)
        #expect(abs(ArtworkWaterfall.clampedAspectRatio(width: 1500, height: 1000) - 1.5) < 0.0001)
    }

    @Test("多页长列表追加时前缀列号与顺序零重排，且无漏项或重复")
    func multiPageAppendsPreservePrefixOrderWithoutOverlapOrDuplicates() {
        let sizes: [(Int, Int)] = [
            (1200, 1600),
            (1600, 1000),
            (600, 9000),   // 极端长图
            (5000, 400),   // 极端横图
            (0, 0),        // 缺失尺寸
            (1200, 1200)
        ]

        var allWorks: [Artwork] = []
        var previousPlacements: [Int: (column: Int, row: Int)] = [:]

        for page in 0..<10 {
            let startID = page * 30 + 1
            for offset in 0..<30 {
                let id = startID + offset
                let (w, h) = sizes[(page + offset) % sizes.count]
                allWorks.append(Self.makeWork(id: id, width: w, height: h))
            }
            // 故意混入一条已存在 ID，验证分布器自动去重
            if let first = allWorks.first {
                allWorks.append(first)
            }

            let lanes = ArtworkWaterfall.distribute(allWorks, columns: 2, imageWidth: 180, overhead: 68)
            var currentPlacements: [Int: (column: Int, row: Int)] = [:]
            for (colIdx, lane) in lanes.enumerated() {
                for (rowIdx, item) in lane.enumerated() {
                    #expect(currentPlacements[item.id] == nil)
                    currentPlacements[item.id] = (colIdx, rowIdx)
                }
            }

            // 所有历史前缀作品必须留在原列原位置（零重排）
            for (id, prev) in previousPlacements {
                let curr = currentPlacements[id]
                #expect(curr?.column == prev.column)
                #expect(curr?.row == prev.row)
            }

            let expectedUniqueCount = (page + 1) * 30
            #expect(currentPlacements.count == expectedUniqueCount)
            previousPlacements = currentPlacements
        }
    }

    @Test("默认两列、两列与三列切换、大字号强制单列")
    @MainActor
    func layoutColumnsRespectDefaultToggleAndAccessibilitySize() {
        #expect(ArtworkGrid.defaultColumns == 2)

        let compactTwo = ShizukuGridLayout(paneWidth: 390, isRegularWidth: false, compactColumns: 2, isAccessibilitySize: false)
        #expect(compactTwo.columns == 2)

        let compactThree = ShizukuGridLayout(paneWidth: 390, isRegularWidth: false, compactColumns: 3, isAccessibilitySize: false)
        #expect(compactThree.columns == 3)

        let accessibleCompact = ShizukuGridLayout(paneWidth: 390, isRegularWidth: false, compactColumns: 3, isAccessibilitySize: true)
        #expect(accessibleCompact.columns == 1)

        let accessibleRegular = ShizukuGridLayout(paneWidth: 1180, isRegularWidth: true, compactColumns: 2, regularColumnOverride: 4, isAccessibilitySize: true)
        #expect(accessibleRegular.columns == 1)
    }

    @Test("PixivImageLoader 支持缩略图降采样、LRU 字节上限控制与离屏任务取消")
    func imageLoaderDownsamplingLRUBudgetAndCancellation() async throws {
        let png128 = try Self.makeSolidPNG(width: 128, height: 128)
        let bytesPer128 = 128 * 128 * 4 // 65,536 bytes

        let session = MockURLProtocol.makeSession { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, png128)
        }

        // 限制解码内存预算为 2 张 128x128 图像大小，验证连续 15 张往返加载不会持续涨内存
        let budget = bytesPer128 * 2
        let loader = PixivImageLoader(session: session, maxEntries: 32, maxMemoryBytes: budget)

        // 1. 缩略图降采样：请求 maxPixelSize = 32，输出尺寸应 <= 32px
        let thumbURL = URL(string: "https://i.pximg.net/thumb-test.png")!
        let thumb = try await loader.image(for: thumbURL, maxPixelSize: 32)
        #expect(thumb.width <= 32)
        #expect(thumb.height <= 32)

        // 2. LRU 字节上限：加载 15 张不同原图后，解码内存始终 <= budget，热点图留在缓存中
        let urls = (1...15).map { URL(string: "https://i.pximg.net/lru-\($0).png")! }
        for url in urls {
            _ = try await loader.image(for: url)
            let used = await loader.decodedMemoryBytes()
            #expect(used <= budget)
        }
        // 访问倒数第二张（urls[13]）使其晋升为 MRU，再加载一张新图应淘汰 urls[14] 之外更旧的项
        #expect(loader.cachedImageSync(for: urls[13]) != nil)
        #expect(loader.cachedImageSync(for: urls[0]) == nil)

        // 3. 离屏任务取消后不会卡住后续重新请求
        let slowURL = URL(string: "https://i.pximg.net/cancel-test.png")!
        let cancelCounter = OSAllocatedUnfairLock(initialState: 0)
        let slowSession = MockURLProtocol.makeSession { request in
            cancelCounter.withLock { $0 += 1 }
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, png128)
        }
        let slowLoader = PixivImageLoader(session: slowSession, maxEntries: 16, maxMemoryBytes: budget)
        let canceledTask = Task {
            try await slowLoader.image(for: slowURL, maxPixelSize: 64)
        }
        canceledTask.cancel()
        _ = await canceledTask.result

        let retryImage = try await slowLoader.image(for: slowURL, maxPixelSize: 64)
        #expect(retryImage.width <= 64)
    }

    private static func makeSolidPNG(width: Int, height: Int) throws -> Data {
        var bytes = [UInt8](repeating: 180, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        let context = try #require(
            CGContext(
                data: &bytes,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo.rawValue
            )
        )
        let cgImage = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil)
        )
        CGImageDestinationAddImage(destination, cgImage, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }
}
