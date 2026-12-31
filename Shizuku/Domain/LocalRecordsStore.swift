import CoreGraphics
import Foundation
import Observation

struct BrowsingHistoryEntry: Identifiable, Codable, Hashable, Sendable {
    let artworkID: Int
    let title: String
    let artist: String
    let artistID: Int?
    let assetName: String?
    let previewURL: URL?
    let fullURL: URL?
    let avatarAssetName: String?
    let avatarURL: URL?
    let date: String
    let tags: [String]
    let pageCount: Int
    let visitedAt: Date

    var id: Int { artworkID }

    var media: ArtworkMedia {
        if let previewURL {
            return .remote(preview: previewURL, full: fullURL ?? previewURL)
        }
        return .asset(assetName ?? "midsummer")
    }

    var avatarMedia: ArtworkMedia? {
        if let avatarURL {
            return .remote(preview: avatarURL, full: avatarURL)
        }
        if let avatarAssetName {
            return .asset(avatarAssetName)
        }
        return nil
    }

    init(work: Artwork, visitedAt: Date = Date()) {
        self.artworkID = work.id
        self.title = work.title
        self.artist = work.artist
        self.artistID = work.artistID
        switch work.media {
        case let .asset(name):
            self.assetName = name
            self.previewURL = nil
            self.fullURL = nil
        case let .remote(preview, full):
            self.assetName = nil
            self.previewURL = preview
            self.fullURL = full
        }
        switch work.avatar {
        case let .asset(name):
            self.avatarAssetName = name
            self.avatarURL = nil
        case let .remote(preview, _):
            self.avatarAssetName = nil
            self.avatarURL = preview
        case nil:
            self.avatarAssetName = nil
            self.avatarURL = nil
        }
        self.date = work.date
        self.tags = work.tags
        self.pageCount = work.pageCount
        self.visitedAt = visitedAt
    }

    func toArtwork() -> Artwork {
        Artwork(
            id: artworkID,
            media: media,
            pages: [media],
            avatar: avatarMedia,
            title: title,
            artist: artist,
            artistID: artistID,
            date: date,
            tags: tags,
            pageCount: pageCount
        )
    }
}

enum DownloadTaskStatus: String, Codable, Hashable, Sendable {
    case running
    case succeeded
    case failed
}

struct DownloadTaskRecord: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let artworkID: Int
    let title: String
    let artist: String
    let assetName: String?
    let previewURL: URL?
    let fullURL: URL?
    let totalCount: Int
    var savedCount: Int
    var status: DownloadTaskStatus
    var errorMessage: String?
    let createdAt: Date

    var media: ArtworkMedia {
        if let previewURL {
            return .remote(preview: previewURL, full: fullURL ?? previewURL)
        }
        return .asset(assetName ?? "midsummer")
    }
}

@MainActor
@Observable
final class LocalRecordsStore {
    private let defaults: UserDefaults
    private let maxHistoryEntries = 200
    private let maxDownloadEntries = 100

    private(set) var history: [BrowsingHistoryEntry]
    private(set) var downloads: [DownloadTaskRecord]
    private(set) var isSavingImage = false
    var toastMessage: String?
    var saveError: String?
    @ObservationIgnored private var toastDismissTask: Task<Void, Never>?

    private enum Keys {
        static let history = "records.browsingHistory"
        static let downloads = "records.downloadTasks"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let raw = defaults.data(forKey: Keys.history),
           let decoded = try? JSONDecoder().decode([BrowsingHistoryEntry].self, from: raw) {
            history = decoded
        } else {
            history = []
        }

        if let raw = defaults.data(forKey: Keys.downloads),
           let decoded = try? JSONDecoder().decode([DownloadTaskRecord].self, from: raw) {
            downloads = decoded
        } else {
            downloads = []
        }
    }

    // MARK: - Browsing History

    func recordVisit(_ work: Artwork) {
        history.removeAll { $0.artworkID == work.id }
        history.insert(BrowsingHistoryEntry(work: work), at: 0)
        if history.count > maxHistoryEntries {
            history.removeLast(history.count - maxHistoryEntries)
        }
        persistHistory()
    }

    func removeHistory(artworkID: Int) {
        history.removeAll { $0.artworkID == artworkID }
        persistHistory()
    }

    func clearHistory() {
        history = []
        defaults.removeObject(forKey: Keys.history)
    }

    // MARK: - Downloads

    @discardableResult
    func beginDownload(for work: Artwork, totalCount: Int) -> UUID {
        let id = UUID()
        let assetName: String?
        let previewURL: URL?
        let fullURL: URL?
        switch work.media {
        case let .asset(name):
            assetName = name
            previewURL = nil
            fullURL = nil
        case let .remote(preview, full):
            assetName = nil
            previewURL = preview
            fullURL = full
        }

        let record = DownloadTaskRecord(
            id: id,
            artworkID: work.id,
            title: work.title,
            artist: work.artist,
            assetName: assetName,
            previewURL: previewURL,
            fullURL: fullURL,
            totalCount: max(totalCount, 1),
            savedCount: 0,
            status: .running,
            errorMessage: nil,
            createdAt: Date()
        )
        downloads.insert(record, at: 0)
        if downloads.count > maxDownloadEntries {
            downloads.removeLast(downloads.count - maxDownloadEntries)
        }
        persistDownloads()
        return id
    }

    func markDownloadSucceeded(taskID: UUID, savedCount: Int) {
        guard let index = downloads.firstIndex(where: { $0.id == taskID }) else { return }
        downloads[index].savedCount = savedCount
        downloads[index].status = .succeeded
        downloads[index].errorMessage = nil
        persistDownloads()
    }

    func markDownloadFailed(taskID: UUID, error: String) {
        guard let index = downloads.firstIndex(where: { $0.id == taskID }) else { return }
        downloads[index].status = .failed
        downloads[index].errorMessage = error
        persistDownloads()
    }

    func removeDownload(id: UUID) {
        downloads.removeAll { $0.id == id }
        persistDownloads()
    }

    func clearFinishedDownloads() {
        downloads.removeAll { $0.status != .running }
        persistDownloads()
    }

    // MARK: - Quick Save & Toast Feedback

    func showToast(_ message: String) {
        toastDismissTask?.cancel()
        toastMessage = message
        toastDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled, let self, self.toastMessage == message else { return }
            self.toastMessage = nil
        }
    }

    func saveImage(
        work: Artwork,
        media: ArtworkMedia,
        pageIndex: Int? = nil,
        using loader: PixivImageLoader
    ) async {
        guard !isSavingImage else { return }
        isSavingImage = true
        let taskID = beginDownload(for: work, totalCount: 1)
        defer { isSavingImage = false }
        do {
            try await PhotoSaveService.save(media: media, using: loader)
            markDownloadSucceeded(taskID: taskID, savedCount: 1)
            if let pageIndex, work.allPages.count > 1 {
                showToast("已保存第 \(pageIndex + 1) 页原图到相册")
            } else {
                showToast("已保存原图到相册")
            }
        } catch {
            markDownloadFailed(taskID: taskID, error: error.localizedDescription)
            saveError = error.localizedDescription
        }
    }

    func saveAllImages(work: Artwork, using loader: PixivImageLoader) async {
        guard !isSavingImage else { return }
        let pages = work.allPages
        isSavingImage = true
        let taskID = beginDownload(for: work, totalCount: pages.count)
        defer { isSavingImage = false }
        do {
            let count = try await PhotoSaveService.saveAll(pages: pages, using: loader)
            markDownloadSucceeded(taskID: taskID, savedCount: count)
            showToast("已保存全部 \(count) 张原图到相册")
        } catch {
            markDownloadFailed(taskID: taskID, error: error.localizedDescription)
            saveError = error.localizedDescription
        }
    }

    func saveFrame(work: Artwork, cgImage: CGImage) async {
        guard !isSavingImage else { return }
        isSavingImage = true
        let taskID = beginDownload(for: work, totalCount: 1)
        defer { isSavingImage = false }
        do {
            try await PhotoSaveService.save(cgImage: cgImage)
            markDownloadSucceeded(taskID: taskID, savedCount: 1)
            showToast("已保存当前动图帧到相册")
        } catch {
            markDownloadFailed(taskID: taskID, error: error.localizedDescription)
            saveError = error.localizedDescription
        }
    }

    private func persistHistory() {
        if let encoded = try? JSONEncoder().encode(history) {
            defaults.set(encoded, forKey: Keys.history)
        }
    }

    private func persistDownloads() {
        if let encoded = try? JSONEncoder().encode(downloads) {
            defaults.set(encoded, forKey: Keys.downloads)
        }
    }
}
