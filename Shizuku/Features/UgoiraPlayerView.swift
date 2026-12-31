import ImageIO
import SwiftUI
import UIKit

struct UgoiraDecodedFrame: Sendable {
    let image: CGImage
    let delayMs: Int
}

struct UgoiraPlayerView: View {
    @Environment(Library.self) private var library
    @Environment(LocalRecordsStore.self) private var records
    @Environment(\.pixivImageLoader) private var loader

    let work: Artwork
    let onSaveFrame: (CGImage) -> Void
    var onSaveCover: (() -> Void)? = nil

    @State private var frames: [UgoiraDecodedFrame] = []
    @State private var currentIndex = 0
    @State private var isPlaying = false
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            if frames.indices.contains(currentIndex) {
                Image(decorative: frames[currentIndex].image, scale: 1)
                    .resizable()
                    .scaledToFit()
            } else {
                FullArtworkImage(media: work.media)
            }

            if isLoading {
                VStack(spacing: 8) {
                    ProgressView()
                        .tint(.white)
                    Text("正在加载动图帧…")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(.black.opacity(0.6), in: .rect(cornerRadius: 14))
            } else if frames.isEmpty {
                Button {
                    Task { await loadUgoira() }
                } label: {
                    Label("播放动图", systemImage: "play.fill")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(.black.opacity(0.65), in: .capsule)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("ugoiraPlayButton")
            }
        }
        .contentShape(.rect)
        .contextMenu {
            if frames.indices.contains(currentIndex) {
                Button("保存当前动图帧到相册", systemImage: "square.and.arrow.down") {
                    onSaveFrame(frames[currentIndex].image)
                }
            }
            if let onSaveCover {
                Button("保存封面原图到相册", systemImage: "photo", action: onSaveCover)
            }
            Divider()
            Button("复制作品 ID", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = String(work.id)
                records.showToast("已复制作品 ID：\(work.id)")
            }
            ShareLink(item: work.pixivWebURL) {
                Label("分享作品链接", systemImage: "square.and.arrow.up")
            }
        }
        .overlay(alignment: .bottom) {
            if !frames.isEmpty {
                controlsBar
                    .padding(.horizontal, 14)
                    .padding(.bottom, 34)
            } else if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.red.opacity(0.85), in: .capsule)
                    .padding(.bottom, 34)
            }
        }
        .task(id: playbackTaskID) {
            await runPlaybackLoop()
        }
        .onDisappear {
            isPlaying = false
        }
    }

    private var playbackTaskID: String {
        "\(work.id)-\(isPlaying)-\(frames.count)"
    }

    private var controlsBar: some View {
        HStack(spacing: 12) {
            Button {
                isPlaying.toggle()
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPlaying ? "暂停动图" : "播放动图")

            Slider(
                value: Binding(
                    get: { Double(currentIndex) },
                    set: {
                        isPlaying = false
                        currentIndex = min(max(Int($0.rounded()), 0), max(frames.count - 1, 0))
                    }
                ),
                in: 0...Double(max(frames.count - 1, 1)),
                step: 1
            )
            .tint(.white)

            Text("\(currentIndex + 1)/\(frames.count)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.white.opacity(0.9))

            if frames.indices.contains(currentIndex) {
                Button {
                    onSaveFrame(frames[currentIndex].image)
                } label: {
                    Image(systemName: "square.and.arrow.down")
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("保存当前帧")
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.black.opacity(0.62), in: .capsule)
    }

    @MainActor
    private func loadUgoira() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let metadata = try await library.ugoiraMetadata(for: work.id)
            let zipData = try await loader.rawData(for: metadata.zipURL)
            let decoded = try await Task.detached(priority: .userInitiated) {
                let files = try UgoiraZipExtractor.extractFiles(from: zipData)
                var result: [UgoiraDecodedFrame] = []
                result.reserveCapacity(metadata.frames.count)
                for frame in metadata.frames {
                    guard let fileData = files[frame.file],
                          let source = CGImageSourceCreateWithData(fileData as CFData, nil),
                          let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil)
                    else { continue }
                    result.append(UgoiraDecodedFrame(image: cgImage, delayMs: frame.delayMs))
                }
                if result.isEmpty {
                    throw UgoiraZipError.decompressionFailed
                }
                return result
            }.value

            frames = decoded
            currentIndex = 0
            isPlaying = true
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func runPlaybackLoop() async {
        guard isPlaying, !frames.isEmpty else { return }
        while !Task.isCancelled && isPlaying {
            let delay = frames.indices.contains(currentIndex) ? frames[currentIndex].delayMs : 80
            try? await Task.sleep(for: .milliseconds(delay))
            guard !Task.isCancelled, isPlaying else { break }
            currentIndex = (currentIndex + 1) % frames.count
        }
    }
}
