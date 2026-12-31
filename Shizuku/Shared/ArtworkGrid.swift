import SwiftUI

struct ArtworkGrid: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(AppSettings.self) private var settings
    let works: [Artwork]
    var columns = 3
    var firstRank: Int?
    var isLoadingMore = false
    var onLoadMore: (() -> Void)?

    private var filteredWorks: [Artwork] {
        settings.visibleWorks(from: works)
    }

    var body: some View {
        let count = typeSize.isAccessibilitySize ? 1 : columns
        let displayed = filteredWorks
        VStack(spacing: 12) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: count), spacing: 10) {
                ForEach(Array(displayed.enumerated()), id: \.element.id) { index, work in
                    NavigationLink(value: work) {
                        ArtworkCard(
                            work: work,
                            rank: firstRank.map { $0 + index },
                            blurReason: settings.blurReason(for: work)
                        )
                    }
                    .buttonStyle(.plain)
                    .contentShape(.contextMenuPreview, .rect(cornerRadius: 14))
                    .artworkImageContextMenu(work: work)
                    .accessibilityIdentifier("work-\(work.id)")
                    .onAppear {
                        if index >= max(displayed.count - 4, 0) {
                            onLoadMore?()
                        }
                    }
                }
            }
            .padding(.horizontal, 15)

            if isLoadingMore {
                ProgressView()
                    .padding(.vertical, 8)
            }
        }
    }
}

private struct ArtworkCard: View {
    @Environment(Library.self) private var library
    let work: Artwork
    let rank: Int?
    let blurReason: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.aspectRatio(rank == nil ? 0.74 : 0.84, contentMode: .fit)
                .overlay {
                    CroppedImage(media: work.media)
                        .blur(radius: blurReason == nil ? 0 : 16)
                }
                .overlay {
                    if let blurReason {
                        Label(blurReason, systemImage: "eye.slash.fill")
                            .font(.caption2.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(.black.opacity(0.65), in: .capsule)
                    }
                }
                .clipShape(.rect(cornerRadius: 11))
                .overlay(alignment: .topLeading) {
                    if let rank { RankBadge(rank: rank).padding(7) }
                }
                .overlay(alignment: .topTrailing) {
                    HStack(spacing: 4) {
                        if work.pageCount > 1 {
                            Text("\(work.pageCount)P")
                                .font(.caption2.bold()).monospacedDigit()
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 3)
                                .background(.black.opacity(0.55), in: .capsule)
                        }
                        if library.isBookmarked(work) {
                            Image(systemName: "heart.fill").font(.caption)
                                .foregroundStyle(.white).padding(6).background(.pink, in: .circle)
                                .accessibilityLabel("已收藏")
                        }
                    }
                    .padding(6)
                }
            Text(work.title).font(.footnote.bold()).padding(.top, 6)
            Text(work.artist).font(.caption).foregroundStyle(.secondary).padding(.bottom, 4)
        }
        .padding(3).lineLimit(1)
        .background(.thinMaterial, in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.quaternary, lineWidth: 0.6) }
        .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
        .contentShape(.rect(cornerRadius: 14))
    }
}

struct RankBadge: View {
    let rank: Int
    var body: some View {
        Text(String(format: "%02d", rank)).font(.caption.bold()).monospacedDigit()
            .padding(.horizontal, 9).padding(.vertical, 6)
            .foregroundStyle(.white).background(.black.opacity(0.5), in: .capsule)
    }
}
