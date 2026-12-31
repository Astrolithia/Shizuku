import SwiftUI

/// Waterfall skeleton that matches `ArtworkGrid`'s responsive column count, spacing, and card geometry.
struct ArtworkGridSkeleton: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var columns = ArtworkGrid.defaultColumns
    var adaptiveRegularColumns = true
    var regularColumnOverride: Int? = nil
    var itemCount = 8

    @State private var gridWidth: CGFloat = 0
    @State private var pulse = false

    private static let aspectRatios: [CGFloat] = [0.75, 1.35, 0.82, 1.0, 0.68, 1.25, 0.78, 1.15, 0.72, 1.3]

    private var resolvedLayout: ShizukuGridLayout {
        let effectiveRegular = adaptiveRegularColumns && horizontalSizeClass == .regular
        let measuredWidth = gridWidth > 0 ? gridWidth : (effectiveRegular ? 900 : 390)
        return ShizukuGridLayout(
            paneWidth: measuredWidth,
            isRegularWidth: effectiveRegular,
            compactColumns: columns,
            regularColumnOverride: regularColumnOverride,
            isAccessibilitySize: typeSize.isAccessibilitySize
        )
    }

    var body: some View {
        let layout = resolvedLayout
        let count = layout.columns
        let contentWidth = max(1, gridWidth > 0 ? gridWidth : (horizontalSizeClass == .regular ? 860 : 360))
        let columnWidth = (contentWidth - CGFloat(count - 1) * layout.columnSpacing) / CGFloat(count)
        let lanes = distributePlaceholders(columns: count, imageWidth: max(1, columnWidth - 6), spacing: layout.rowSpacing)

        HStack(alignment: .top, spacing: layout.columnSpacing) {
            ForEach(lanes.indices, id: \.self) { column in
                VStack(spacing: layout.rowSpacing) {
                    ForEach(lanes[column], id: \.index) { item in
                        skeletonCard(aspectRatio: item.aspectRatio)
                    }
                }
                .frame(minWidth: 0, maxWidth: .infinity)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { gridWidth = $0 }
        .padding(.horizontal, layout.horizontalPadding)
        .opacity(reduceMotion ? 0.72 : (pulse ? 0.48 : 0.86))
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.05).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("正在加载作品网格")
        .accessibilityIdentifier("artworkGridSkeleton")
    }

    private func skeletonCard(aspectRatio: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .aspectRatio(aspectRatio, contentMode: .fit)
                .overlay {
                    RoundedRectangle(cornerRadius: 11)
                        .fill(.quaternary)
                }
                .clipShape(.rect(cornerRadius: 11))

            RoundedRectangle(cornerRadius: 4)
                .fill(.quaternary)
                .frame(height: 11)
                .frame(maxWidth: .infinity)
                .padding(.trailing, 22)

            RoundedRectangle(cornerRadius: 4)
                .fill(.quaternary.opacity(0.75))
                .frame(width: 72, height: 9)
                .padding(.bottom, 4)
        }
        .padding(3)
        .background(.thinMaterial, in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.quaternary, lineWidth: 0.6) }
    }

    private struct PlaceholderItem {
        let index: Int
        let aspectRatio: CGFloat
    }

    private func distributePlaceholders(columns: Int, imageWidth: CGFloat, spacing: CGFloat) -> [[PlaceholderItem]] {
        let total = max(itemCount, columns * 3)
        var lanes = Array(repeating: [PlaceholderItem](), count: columns)
        var heights = Array(repeating: CGFloat.zero, count: columns)
        for idx in 0..<total {
            let ratio = Self.aspectRatios[idx % Self.aspectRatios.count]
            let column = heights.indices.min { heights[$0] < heights[$1] } ?? 0
            lanes[column].append(PlaceholderItem(index: idx, aspectRatio: ratio))
            heights[column] += imageWidth / ratio + 44 + spacing
        }
        return lanes
    }
}

/// Top hero skeleton matching `RankingView`'s single winner card on iPhone or Top-3 podium on iPad.
struct RankingHeroSkeleton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let usesPodiumLayout: Bool
    let paneWidth: CGFloat
    @State private var pulse = false

    var body: some View {
        Group {
            if usesPodiumLayout {
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 19)
                        .fill(.quaternary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 292)

                    VStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 17)
                            .fill(.quaternary)
                            .frame(height: 140)
                        RoundedRectangle(cornerRadius: 17)
                            .fill(.quaternary)
                            .frame(height: 140)
                    }
                    .frame(width: min(380, max(240, paneWidth * 0.36)))
                }
                .padding(.horizontal, paneWidth >= 1080 ? 24 : 22)
            } else {
                Color.clear
                    .aspectRatio(1.8, contentMode: .fit)
                    .overlay {
                        RoundedRectangle(cornerRadius: 19)
                            .fill(.quaternary)
                    }
                    .padding(.horizontal, 14)
            }
        }
        .opacity(reduceMotion ? 0.72 : (pulse ? 0.48 : 0.86))
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.05).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("正在加载榜首作品")
        .accessibilityIdentifier("rankingHeroSkeleton")
    }
}

/// Non-destructive inline banner displayed above existing/cached content during background refresh or refresh errors.
struct FeedRefreshBanner: View {
    let isRefreshing: Bool
    let errorMessage: String?
    let onRetry: () -> Void

    var body: some View {
        if isRefreshing {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("正在更新内容…")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(.thinMaterial, in: .capsule)
            .overlay { Capsule().strokeBorder(.quaternary, lineWidth: 0.6) }
            .accessibilityIdentifier("feedRefreshingBanner")
        } else if let errorMessage {
            HStack(spacing: 10) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.orange)
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("重试", action: onRetry)
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("feedRefreshRetryButton")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.thinMaterial, in: .rect(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.quaternary, lineWidth: 0.6) }
            .padding(.horizontal, 16)
            .accessibilityIdentifier("feedRefreshErrorBanner")
        }
    }
}
