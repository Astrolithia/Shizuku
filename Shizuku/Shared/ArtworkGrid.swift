import SwiftUI

struct ArtworkGrid: View {
    static let defaultColumns = 2

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(AppSettings.self) private var settings

    let works: [Artwork]
    var columns = Self.defaultColumns
    var adaptiveRegularColumns = true
    var regularColumnOverride: Int? = nil
    var firstRank: Int?
    var isLoadingMore = false
    var pagingError: String? = nil
    var onLoadMore: (() -> Void)?
    var onRetryLoadMore: (() -> Void)? = nil

    @State private var gridWidth: CGFloat = 0
    @ScaledMetric(relativeTo: .footnote) private var captionHeight: CGFloat = 36

    private var resolvedLayout: ShizukuGridLayout {
        let effectiveRegular = adaptiveRegularColumns && horizontalSizeClass == .regular
        let measuredWidth = gridWidth > 0 ? gridWidth : (effectiveRegular ? 900 : 390)
        let normalizedCompactColumns = columns == 3 ? 3 : Self.defaultColumns
        return ShizukuGridLayout(
            paneWidth: measuredWidth,
            isRegularWidth: effectiveRegular,
            compactColumns: normalizedCompactColumns,
            regularColumnOverride: regularColumnOverride,
            isAccessibilitySize: typeSize.isAccessibilitySize
        )
    }

    var body: some View {
        let displayed = settings.visibleWorks(from: works)
        let layout = resolvedLayout
        let count = layout.columns
        let contentWidth = max(1, gridWidth > 0 ? gridWidth : (horizontalSizeClass == .regular ? 860 : 360))
        let columnWidth = (contentWidth - CGFloat(count - 1) * layout.columnSpacing) / CGFloat(count)
        let lanes = ArtworkWaterfall.distribute(
            displayed,
            columns: count,
            imageWidth: max(1, columnWidth),
            // Two text lines + 20pt vertical caption padding + row gap.
            overhead: captionHeight + 20 + layout.rowSpacing
        )

        VStack(spacing: 12) {
            HStack(alignment: .top, spacing: layout.columnSpacing) {
                ForEach(lanes.indices, id: \.self) { column in
                    LazyVStack(spacing: layout.rowSpacing) {
                        ForEach(lanes[column]) { item in
                            card(item, total: displayed.count)
                        }
                    }
                    .frame(minWidth: 0, maxWidth: .infinity)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { newWidth in
                let quantized = floor(newWidth)
                if quantized > 1, abs(quantized - gridWidth) >= 1 {
                    gridWidth = quantized
                }
            }
            .padding(.horizontal, layout.horizontalPadding)

            if isLoadingMore {
                ProgressView()
                    .padding(.vertical, 8)
            } else if let pagingError, (onRetryLoadMore ?? onLoadMore) != nil {
                VStack(spacing: 8) {
                    Text(pagingError)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("重试加载更多") {
                        (onRetryLoadMore ?? onLoadMore)?()
                    }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("gridPagingRetryButton")
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
    }

    private func card(_ item: ArtworkWaterfall.Item, total: Int) -> some View {
        NavigationLink(value: item.work) {
            ArtworkCard(
                work: item.work,
                aspectRatio: item.aspectRatio,
                rank: firstRank.map { $0 + item.index },
                blurReason: settings.blurReason(for: item.work)
            )
        }
        .buttonStyle(.plain)
        .contentShape(.contextMenuPreview, .rect(cornerRadius: 16, style: .continuous))
        .artworkImageContextMenu(work: item.work)
        .accessibilityIdentifier("work-\(item.id)")
        .onAppear {
            if pagingError == nil, !isLoadingMore, item.index >= total - 4 {
                onLoadMore?()
            }
        }
    }
}

enum ArtworkWaterfall {
    static let fallbackAspectRatio: CGFloat = 0.75
    static let minAspectRatio: CGFloat = 0.45
    static let maxAspectRatio: CGFloat = 2.0

    static func clampedAspectRatio(width: Int, height: Int) -> CGFloat {
        guard width > 0, height > 0 else { return fallbackAspectRatio }
        let raw = CGFloat(width) / CGFloat(height)
        guard raw.isFinite, raw > 0 else { return fallbackAspectRatio }
        return min(max(raw, minAspectRatio), maxAspectRatio)
    }

    struct Item: Identifiable, Equatable {
        let work: Artwork
        let index: Int
        var id: Int { work.id }
        var aspectRatio: CGFloat {
            ArtworkWaterfall.clampedAspectRatio(width: work.width, height: work.height)
        }
    }

    // Reserve space from metadata before loading images. Appending a page never moves earlier works.
    static func distribute(_ works: [Artwork], columns: Int, imageWidth: CGFloat, overhead: CGFloat) -> [[Item]] {
        let columnCount = max(1, columns)
        let safeWidth = max(1, imageWidth)
        let safeOverhead = max(0, overhead)
        var lanes = Array(repeating: [Item](), count: columnCount)
        var heights = Array(repeating: CGFloat.zero, count: columnCount)
        var seenIDs: Set<Int> = []
        var visibleIndex = 0

        for work in works {
            guard seenIDs.insert(work.id).inserted else { continue }
            var bestColumn = 0
            for candidate in 1..<columnCount where heights[candidate] + 0.001 < heights[bestColumn] {
                bestColumn = candidate
            }
            let item = Item(work: work, index: visibleIndex)
            lanes[bestColumn].append(item)
            heights[bestColumn] += safeWidth / item.aspectRatio + safeOverhead
            visibleIndex += 1
        }
        return lanes
    }
}

private struct ArtworkCard: View {
    @Environment(Library.self) private var library
    let work: Artwork
    let aspectRatio: CGFloat
    let rank: Int?
    let blurReason: String?

    private static let cardShape = RoundedRectangle(cornerRadius: 16, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.aspectRatio(aspectRatio, contentMode: .fit)
                .overlay {
                    CroppedImage(media: work.media, maxPixelSize: 720)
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
                .clipped()
                .overlay(alignment: .topLeading) {
                    if let rank { RankBadge(rank: rank).padding(8) }
                }
                .overlay(alignment: .topTrailing) {
                    HStack(spacing: 5) {
                        if work.pageCount > 1 {
                            Text("\(work.pageCount)P")
                                .font(.caption2.bold()).monospacedDigit()
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(.black.opacity(0.58), in: .capsule)
                        }
                        if library.isBookmarked(work) {
                            Image(systemName: "heart.fill").font(.caption)
                                .foregroundStyle(.white).padding(6).background(.pink, in: .circle)
                                .accessibilityLabel("已收藏")
                        }
                    }
                    .padding(8)
                }

            VStack(alignment: .leading, spacing: 4) {
                Text(work.title)
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Avatar(work: work, size: 15)
                    Text(work.artist)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 11)
            .padding(.top, 9)
            .padding(.bottom, 11)
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(Self.cardShape)
        .overlay {
            Self.cardShape.strokeBorder(.primary.opacity(0.08), lineWidth: 0.6)
        }
        .shadow(color: .black.opacity(0.08), radius: 6, y: 3)
        .contentShape(Self.cardShape)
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
