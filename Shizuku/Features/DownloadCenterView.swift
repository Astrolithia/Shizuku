import SwiftUI

struct DownloadCenterView: View {
    @Environment(LocalRecordsStore.self) private var records
    @Environment(\.pixivImageLoader) private var loader

    var body: some View {
        Group {
            if records.downloads.isEmpty {
                ContentUnavailableView(
                    "暂无下载任务",
                    systemImage: "arrow.down.circle",
                    description: Text("在作品详情页或全屏查看器中保存原图时，下载状态和记录会显示在这里。")
                )
            } else {
                List {
                    ForEach(records.downloads) { item in
                        HStack(spacing: 12) {
                            CroppedImage(media: item.media)
                                .frame(width: 52, height: 68)
                                .clipShape(.rect(cornerRadius: 8))

                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title)
                                    .font(.headline)
                                    .lineLimit(1)

                                Text("\(item.artist) · ID \(item.artworkID)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)

                                statusRow(for: item)
                            }

                            Spacer(minLength: 4)

                            if item.status == .failed {
                                Button("重试") {
                                    Task { await retry(item) }
                                }
                                .font(.caption.bold())
                                .buttonStyle(.bordered)
                            }
                        }
                        .padding(.vertical, 2)
                        .accessibilityIdentifier("downloadRecord-\(item.artworkID)")
                    }
                    .onDelete { offsets in
                        for idx in offsets where records.downloads.indices.contains(idx) {
                            records.removeDownload(id: records.downloads[idx].id)
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("下载任务")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if records.downloads.contains(where: { $0.status != .running }) {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("清理已完成") {
                        records.clearFinishedDownloads()
                    }
                    .accessibilityIdentifier("clearDownloadsButton")
                }
            }
        }
    }

    @ViewBuilder
    private func statusRow(for item: DownloadTaskRecord) -> some View {
        switch item.status {
        case .running:
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("正在保存（共 \(item.totalCount) 张）…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .succeeded:
            Label("已保存 \(item.savedCount) 张 · \(item.createdAt.formatted(date: .omitted, time: .shortened))", systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
        case .failed:
            Label(item.errorMessage ?? "保存失败", systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.red)
                .lineLimit(2)
        }
    }

    @MainActor
    private func retry(_ item: DownloadTaskRecord) async {
        let placeholder = Artwork(
            id: item.artworkID,
            media: item.media,
            title: item.title,
            artist: item.artist,
            date: "",
            tags: []
        )
        let newTaskID = records.beginDownload(for: placeholder, totalCount: 1)
        do {
            try await PhotoSaveService.save(media: item.media, using: loader)
            records.markDownloadSucceeded(taskID: newTaskID, savedCount: 1)
            records.removeDownload(id: item.id)
        } catch {
            records.markDownloadFailed(taskID: newTaskID, error: error.localizedDescription)
        }
    }
}
