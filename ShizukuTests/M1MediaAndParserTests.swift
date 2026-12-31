import Compression
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Shizuku

@Suite("M1 HTML 简介、多图 DTO 与 Ugoira 解包")
struct M1MediaAndParserTests {
    @Test("HTML 简介解析换行、实体、粗体与外链")
    func htmlCaptionParsing() throws {
        let html = """
        夏天的海 &amp; 星空<br /><strong>第二行</strong> <a href="https://example.com/art?a=1&amp;b=2">查看主页</a> &#39;ok&#39;
        """
        let attributed = try #require(PixivHTMLParser.attributedCaption(from: html))
        let plain = String(attributed.characters)
        #expect(plain.contains("夏天的海 & 星空\n第二行 查看主页 'ok'"))

        let linkRuns = attributed.runs.compactMap(\.link)
        #expect(linkRuns.contains(URL(string: "https://example.com/art?a=1&b=2")!))
        #expect(PixivHTMLParser.attributedCaption(from: "   <br /> ") == nil)
    }

    @Test("ZIP 解包支持 Stored(0) 与 Deflate(8) 并拒绝损坏包")
    func zipExtractionStoredAndDeflate() throws {
        let frame0 = Data("JPEG-FRAME-0-DATA".utf8)
        let frame1 = Data(repeating: 0x41, count: 128) + Data("END".utf8)

        let storedZip = makeTestZip(entries: [
            ("000000.jpg", frame0, false),
            ("000001.jpg", frame1, false)
        ])
        let storedExtracted = try UgoiraZipExtractor.extractFiles(from: storedZip)
        #expect(storedExtracted["000000.jpg"] == frame0)
        #expect(storedExtracted["000001.jpg"] == frame1)

        let deflateZip = makeTestZip(entries: [
            ("000000.jpg", frame0, true),
            ("000001.jpg", frame1, true)
        ])
        let deflateExtracted = try UgoiraZipExtractor.extractFiles(from: deflateZip)
        #expect(deflateExtracted["000000.jpg"] == frame0)
        #expect(deflateExtracted["000001.jpg"] == frame1)

        #expect(throws: UgoiraZipError.invalidArchive) {
            _ = try UgoiraZipExtractor.extractFiles(from: Data("not a zip".utf8))
        }
    }

    @Test("多图与元信息 DTO 解码完整保留全部页面与标识")
    func multiPageAndMetadataDecoding() throws {
        let json = """
        {
          "illusts": [
            {
              "id": 88001,
              "title": "多页漫画",
              "type": "manga",
              "caption": "第一话<br />请多指教",
              "image_urls": {
                "square_medium": "https://i.pximg.net/s0.jpg",
                "medium": "https://i.pximg.net/m0.jpg",
                "large": "https://i.pximg.net/l0.jpg"
              },
              "user": {
                "id": 55,
                "name": "花音",
                "account": "kanon",
                "profile_image_urls": { "medium": "https://i.pximg.net/u55.jpg" },
                "is_followed": false
              },
              "tags": [{ "name": "漫画", "translated_name": "漫画" }],
              "create_date": "2026-08-01T10:00:00+09:00",
              "page_count": 2,
              "width": 1600,
              "height": 2200,
              "x_restrict": 1,
              "illust_ai_type": 2,
              "series": { "id": 700, "title": "夏日连载" },
              "meta_single_page": {},
              "meta_pages": [
                {
                  "image_urls": {
                    "large": "https://i.pximg.net/l0.jpg",
                    "original": "https://i.pximg.net/o0.png"
                  }
                },
                {
                  "image_urls": {
                    "large": "https://i.pximg.net/l1.jpg",
                    "original": "https://i.pximg.net/o1.png"
                  }
                }
              ],
              "total_view": 32100,
              "total_bookmarks": 4500,
              "is_bookmarked": false,
              "is_muted": false
            }
          ]
        }
        """

        let dto = try JSONDecoder().decode(PixivIllustrationFeedDTO.self, from: Data(json.utf8))
        let work = try #require(dto.toFeedPage().works.first)

        #expect(work.allPages.count == 2)
        #expect(work.allPages[0].fullURL?.absoluteString == "https://i.pximg.net/o0.png")
        #expect(work.allPages[1].fullURL?.absoluteString == "https://i.pximg.net/o1.png")
        #expect(work.width == 1600)
        #expect(work.height == 2200)
        #expect(work.totalViews == 32100)
        #expect(work.isAIGenerated)
        #expect(work.xRestrict == 1)
        #expect(work.series == ArtworkSeries(id: 700, title: "夏日连载"))
        #expect(PixivHTMLParser.plainText(from: work.caption) == "第一话\n请多指教")
    }

    @Test("Ugoira 元数据接口请求与解码")
    func ugoiraMetadataEndpoint() async throws {
        let json = """
        {
          "ugoira_metadata": {
            "zip_urls": {
              "medium": "https://i.pximg.net/img-zip-ugoira/img/2026/08/01/777_ugoira600x600.zip"
            },
            "frames": [
              { "file": "000000.jpg", "delay": 80 },
              { "file": "000001.jpg", "delay": 120 }
            ]
          }
        }
        """
        let session = MockURLProtocol.makeSession { request in
            #expect(request.url?.path == "/v1/ugoira/metadata")
            let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            #expect(items.first(where: { $0.name == "illust_id" })?.value == "777")
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(json.utf8))
        }

        let client = PixivAPIClient(
            session: session,
            tokenProvider: { "tok" },
            tokenRefresher: { "tok" }
        )
        let metadata = try await client.ugoiraMetadata(illustID: 777)
        #expect(metadata.zipURL.lastPathComponent == "777_ugoira600x600.zip")
        #expect(metadata.frames == [
            UgoiraFrame(file: "000000.jpg", delayMs: 80),
            UgoiraFrame(file: "000001.jpg", delayMs: 120)
        ])
    }

    @Test("PixivImageLoader 同步缓存命中与不同图片 URL 切换互不串图")
    func imageLoaderSyncCacheAndDistinctURLs() async throws {
        let urlA = URL(string: "https://i.pximg.net/img-master/img/hero-a.png")!
        let urlB = URL(string: "https://i.pximg.net/img-master/img/hero-b.png")!
        let pngA = try makeSolidPNG(width: 2, height: 2, red: 255, green: 0, blue: 0)
        let pngB = try makeSolidPNG(width: 4, height: 4, red: 0, green: 128, blue: 255)

        let session = MockURLProtocol.makeSession { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            if request.url == urlA {
                return (response, pngA)
            }
            if request.url == urlB {
                return (response, pngB)
            }
            return (HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }

        let loader = PixivImageLoader(session: session)
        #expect(loader.cachedImageSync(for: urlA) == nil)
        #expect(loader.cachedImageSync(for: urlB) == nil)

        let imageA = try await loader.image(for: urlA)
        #expect(imageA.width == 2)
        #expect(loader.cachedImageSync(for: urlA)?.width == 2)
        #expect(loader.cachedImageSync(for: urlB) == nil)

        let imageB = try await loader.image(for: urlB)
        #expect(imageB.width == 4)
        #expect(loader.cachedImageSync(for: urlA)?.width == 2)
        #expect(loader.cachedImageSync(for: urlB)?.width == 4)

        await loader.clearMemory()
        #expect(loader.cachedImageSync(for: urlA) == nil)
        #expect(loader.cachedImageSync(for: urlB) == nil)
    }

    private func makeSolidPNG(width: Int, height: Int, red: UInt8, green: UInt8, blue: UInt8) throws -> Data {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for i in stride(from: 0, to: bytes.count, by: 4) {
            bytes[i] = red
            bytes[i + 1] = green
            bytes[i + 2] = blue
            bytes[i + 3] = 255
        }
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

    // Minimal ZIP builder for unit tests (method 0 stored / method 8 raw deflate).
    private func makeTestZip(entries: [(name: String, content: Data, deflate: Bool)]) -> Data {
        var archive = Data()
        var centralDir = Data()

        for entry in entries {
            let nameData = Data(entry.name.utf8)
            let method: UInt16 = entry.deflate ? 8 : 0
            let payload: Data = entry.deflate ? rawDeflate(entry.content) : entry.content
            let localOffset = UInt32(archive.count)

            archive.appendLE(UInt32(0x0403_4b50))
            archive.appendLE(UInt16(20))
            archive.appendLE(UInt16(0))
            archive.appendLE(method)
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt32(0))
            archive.appendLE(UInt32(payload.count))
            archive.appendLE(UInt32(entry.content.count))
            archive.appendLE(UInt16(nameData.count))
            archive.appendLE(UInt16(0))
            archive.append(nameData)
            archive.append(payload)

            centralDir.appendLE(UInt32(0x0201_4b50))
            centralDir.appendLE(UInt16(20))
            centralDir.appendLE(UInt16(20))
            centralDir.appendLE(UInt16(0))
            centralDir.appendLE(method)
            centralDir.appendLE(UInt16(0))
            centralDir.appendLE(UInt16(0))
            centralDir.appendLE(UInt32(0))
            centralDir.appendLE(UInt32(payload.count))
            centralDir.appendLE(UInt32(entry.content.count))
            centralDir.appendLE(UInt16(nameData.count))
            centralDir.appendLE(UInt16(0))
            centralDir.appendLE(UInt16(0))
            centralDir.appendLE(UInt16(0))
            centralDir.appendLE(UInt16(0))
            centralDir.appendLE(UInt32(0))
            centralDir.appendLE(localOffset)
            centralDir.append(nameData)
        }

        let cdOffset = UInt32(archive.count)
        let cdSize = UInt32(centralDir.count)
        archive.append(centralDir)

        archive.appendLE(UInt32(0x0605_4b50))
        archive.appendLE(UInt16(0))
        archive.appendLE(UInt16(0))
        archive.appendLE(UInt16(entries.count))
        archive.appendLE(UInt16(entries.count))
        archive.appendLE(cdSize)
        archive.appendLE(cdOffset)
        archive.appendLE(UInt16(0))
        return archive
    }

    private func rawDeflate(_ source: Data) -> Data {
        var destination = Data(count: max(source.count * 2, 128))
        let count = destination.withUnsafeMutableBytes { dstBuf in
            source.withUnsafeBytes { srcBuf in
                compression_encode_buffer(
                    dstBuf.bindMemory(to: UInt8.self).baseAddress!,
                    dstBuf.count,
                    srcBuf.bindMemory(to: UInt8.self).baseAddress!,
                    source.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        destination.count = count
        return destination
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    mutating func appendLE(_ value: UInt32) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}
