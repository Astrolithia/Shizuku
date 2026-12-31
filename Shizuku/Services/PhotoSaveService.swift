import Foundation
import ImageIO
import Photos
import UIKit
import UniformTypeIdentifiers

enum PhotoSaveError: LocalizedError, Sendable {
    case permissionDenied
    case unreadableImage
    case saveFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            "未获得相册写入权限，请在系统设置中允许 Shizuku 添加照片。"
        case .unreadableImage:
            "无法读取待保存的原图数据。"
        case let .saveFailed(reason):
            "保存到相册失败：\(reason)"
        }
    }
}

enum PhotoSaveService {
    static func save(media: ArtworkMedia, using loader: PixivImageLoader) async throws {
        try await ensureAddOnlyPermission()
        let data = try await imageData(for: media, using: loader)
        try await writeImageDataToPhotoLibrary(data)
    }

    static func saveAll(pages: [ArtworkMedia], using loader: PixivImageLoader) async throws -> Int {
        try await ensureAddOnlyPermission()
        var savedCount = 0
        for page in pages {
            let data = try await imageData(for: page, using: loader)
            try await writeImageDataToPhotoLibrary(data)
            savedCount += 1
        }
        return savedCount
    }

    static func save(cgImage: CGImage) async throws {
        try await ensureAddOnlyPermission()
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw PhotoSaveError.unreadableImage
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw PhotoSaveError.unreadableImage
        }
        try await writeImageDataToPhotoLibrary(data as Data)
    }

    private static func ensureAddOnlyPermission() async throws {
        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        switch status {
        case .authorized, .limited:
            return
        case .notDetermined:
            let next = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard next == .authorized || next == .limited else {
                throw PhotoSaveError.permissionDenied
            }
        default:
            throw PhotoSaveError.permissionDenied
        }
    }

    private static func imageData(for media: ArtworkMedia, using loader: PixivImageLoader) async throws -> Data {
        switch media {
        case let .asset(name):
            guard let data = await MainActor.run(body: { UIImage(named: name)?.pngData() }) else {
                throw PhotoSaveError.unreadableImage
            }
            return data
        case let .remote(_, full):
            return try await loader.rawData(for: full)
        }
    }

    private static func writeImageDataToPhotoLibrary(_ data: Data) async throws {
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: data, options: nil)
            }
        } catch {
            throw PhotoSaveError.saveFailed(error.localizedDescription)
        }
    }
}
