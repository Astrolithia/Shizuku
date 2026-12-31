import SwiftUI

struct ArtworkGrid: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let works: [Artwork]
    var columns = 3
    var firstRank: Int?

    var body: some View {
        let count = typeSize.isAccessibilitySize ? 1 : columns
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: count), spacing: 10) {
            ForEach(Array(works.enumerated()), id: \.element.id) { index, work in
                NavigationLink(value: work) {
                    ArtworkCard(work: work, rank: firstRank.map { $0 + index })
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("work-\(work.id)")
            }
        }
        .padding(.horizontal, 15)
    }
}

private struct ArtworkCard: View {
    @Environment(Library.self) private var library
    let work: Artwork
    let rank: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.aspectRatio(rank == nil ? 0.74 : 0.84, contentMode: .fit)
                .overlay { CroppedImage(name: work.image) }
                .clipShape(.rect(cornerRadius: 11))
                .overlay(alignment: .topLeading) {
                    if let rank { RankBadge(rank: rank).padding(7) }
                }
                .overlay(alignment: .topTrailing) {
                    if library.bookmarks.contains(work.id) {
                        Image(systemName: "heart.fill").font(.caption)
                            .foregroundStyle(.white).padding(6).background(.pink, in: .circle)
                            .padding(6).accessibilityLabel("已收藏")
                    }
                }
            Text(work.title).font(.footnote.bold()).padding(.top, 6)
            Text(work.artist).font(.caption).foregroundStyle(.secondary).padding(.bottom, 4)
        }
        .padding(3).lineLimit(1)
        .background(.thinMaterial, in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.quaternary, lineWidth: 0.6) }
        .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
        .contentShape(.rect)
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
