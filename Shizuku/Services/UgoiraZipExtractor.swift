import Compression
import Foundation

enum UgoiraZipError: LocalizedError, Equatable, Sendable {
    case invalidArchive
    case unsupportedCompression(UInt16)
    case decompressionFailed

    var errorDescription: String? {
        switch self {
        case .invalidArchive:
            "动图压缩包格式无效。"
        case let .unsupportedCompression(method):
            "不支持的动图压缩格式（\(method)）。"
        case .decompressionFailed:
            "动图帧解压失败。"
        }
    }
}

enum UgoiraZipExtractor {
    private static let eocdSignature: UInt32 = 0x0605_4b50
    private static let centralHeaderSignature: UInt32 = 0x0201_4b50
    private static let localHeaderSignature: UInt32 = 0x0403_4b50

    /// Extracts all files from a standard ZIP archive (Stored method 0 and Deflate method 8).
    static func extractFiles(from data: Data) throws -> [String: Data] {
        guard data.count >= 22 else { throw UgoiraZipError.invalidArchive }

        let searchStart = max(0, data.count - 65_557)
        var eocdOffset: Int?
        var cursor = data.count - 22
        while cursor >= searchStart {
            if readUInt32(data, at: cursor) == eocdSignature {
                eocdOffset = cursor
                break
            }
            cursor -= 1
        }
        guard let eocdOffset else { throw UgoiraZipError.invalidArchive }

        let entryCount = Int(readUInt16(data, at: eocdOffset + 10))
        let centralDirOffset = Int(readUInt32(data, at: eocdOffset + 16))
        guard centralDirOffset >= 0, centralDirOffset <= eocdOffset else {
            throw UgoiraZipError.invalidArchive
        }

        var files: [String: Data] = [:]
        var pos = centralDirOffset

        for _ in 0..<entryCount {
            guard pos + 46 <= data.count,
                  readUInt32(data, at: pos) == centralHeaderSignature
            else {
                throw UgoiraZipError.invalidArchive
            }

            let method = readUInt16(data, at: pos + 10)
            let compressedSize = Int(readUInt32(data, at: pos + 20))
            let uncompressedSize = Int(readUInt32(data, at: pos + 24))
            let nameLength = Int(readUInt16(data, at: pos + 28))
            let extraLength = Int(readUInt16(data, at: pos + 30))
            let commentLength = Int(readUInt16(data, at: pos + 32))
            let localHeaderOffset = Int(readUInt32(data, at: pos + 42))

            let nameStart = pos + 46
            let nameEnd = nameStart + nameLength
            guard nameEnd <= data.count else { throw UgoiraZipError.invalidArchive }
            let name = String(decoding: data[nameStart..<nameEnd], as: UTF8.self)
            pos = nameEnd + extraLength + commentLength

            if name.hasSuffix("/") { continue }

            guard localHeaderOffset >= 0,
                  localHeaderOffset + 30 <= data.count,
                  readUInt32(data, at: localHeaderOffset) == localHeaderSignature
            else {
                throw UgoiraZipError.invalidArchive
            }

            let localNameLength = Int(readUInt16(data, at: localHeaderOffset + 26))
            let localExtraLength = Int(readUInt16(data, at: localHeaderOffset + 28))
            let payloadStart = localHeaderOffset + 30 + localNameLength + localExtraLength
            let payloadEnd = payloadStart + compressedSize
            guard payloadStart >= 0, payloadEnd <= data.count else {
                throw UgoiraZipError.invalidArchive
            }

            let payload = data[payloadStart..<payloadEnd]
            let content: Data
            switch method {
            case 0:
                content = Data(payload)
            case 8:
                content = try inflateRawDeflate(Data(payload), expectedSize: uncompressedSize)
            default:
                throw UgoiraZipError.unsupportedCompression(method)
            }
            files[name] = content
        }

        return files
    }

    private static func inflateRawDeflate(_ compressed: Data, expectedSize: Int) throws -> Data {
        guard expectedSize >= 0 else { throw UgoiraZipError.decompressionFailed }
        if expectedSize == 0 { return Data() }

        let capacity = max(expectedSize, 64)
        var output = Data(count: capacity)
        let decodedCount = output.withUnsafeMutableBytes { dstBuffer in
            compressed.withUnsafeBytes { srcBuffer in
                guard let dst = dstBuffer.bindMemory(to: UInt8.self).baseAddress,
                      let src = srcBuffer.bindMemory(to: UInt8.self).baseAddress
                else {
                    return 0
                }
                return compression_decode_buffer(
                    dst,
                    capacity,
                    src,
                    compressed.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        guard decodedCount > 0 else {
            throw UgoiraZipError.decompressionFailed
        }
        output.count = decodedCount
        return output
    }

    private static func readUInt16(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }
}
