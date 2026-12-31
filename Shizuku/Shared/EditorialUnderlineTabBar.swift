import SwiftUI

// MARK: - Editorial Underline Geometry Engine

struct EditorialUnderlineFrame: Equatable, Sendable {
    let minX: CGFloat
    let width: CGFloat
}

enum EditorialUnderlineGeometry {
    static let minimumIndicatorWidth: CGFloat = 20

    /// Computes an elastic leading-edge stretch / trailing-edge follow underline frame
    /// matching continuous horizontal paging progress (`0 ... tabFrames.count - 1`).
    static func indicatorFrame(
        tabFrames: [CGRect],
        progress: CGFloat,
        reduceMotion: Bool = false
    ) -> EditorialUnderlineFrame? {
        guard !tabFrames.isEmpty else { return nil }
        let maxIndex = tabFrames.count - 1
        let clamped = min(max(progress, 0), CGFloat(maxIndex))

        if reduceMotion || maxIndex == 0 {
            let snapped = min(max(Int(clamped.rounded()), 0), maxIndex)
            let rect = tabFrames[snapped]
            return EditorialUnderlineFrame(
                minX: rect.minX,
                width: max(minimumIndicatorWidth, rect.width)
            )
        }

        let lowIndex = Int(floor(clamped))
        let highIndex = min(maxIndex, Int(ceil(clamped)))
        let fraction = clamped - CGFloat(lowIndex)

        let lowRect = tabFrames[lowIndex]
        let highRect = tabFrames[highIndex]

        if lowIndex == highIndex || fraction <= 0.0001 {
            return EditorialUnderlineFrame(
                minX: lowRect.minX,
                width: max(minimumIndicatorWidth, lowRect.width)
            )
        }

        // Leading edge reaches toward the destination tab faster than the trailing edge departs.
        let lead = min(1, fraction * 1.45)
        let trail = max(0, (fraction - 0.25) / 0.75)

        let left = lowRect.minX + (highRect.minX - lowRect.minX) * trail
        let right = lowRect.maxX + (highRect.maxX - lowRect.maxX) * lead
        return EditorialUnderlineFrame(
            minX: left,
            width: max(minimumIndicatorWidth, right - left)
        )
    }

    static func nearestIndex(for progress: CGFloat, count: Int) -> Int {
        guard count > 0 else { return 0 }
        let clamped = min(max(progress, 0), CGFloat(count - 1))
        return min(max(Int(clamped.rounded()), 0), count - 1)
    }
}

// MARK: - Editorial Underline Tab Bar (Scheme A)

struct EditorialTabOption: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    var systemImage: String? = nil
    let accessibilityIdentifier: String
}

struct EditorialUnderlineTabBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    let options: [EditorialTabOption]
    let selectedID: String
    let progress: CGFloat
    let horizontalPadding: CGFloat
    let containerIdentifier: String
    let onSelect: (EditorialTabOption) -> Void

    @State private var tabFrames: [Int: CGRect] = [:]

    private let coordinateSpaceName = "EditorialUnderlineTabBarSpace"

    private var activeVisualIndex: Int {
        EditorialUnderlineGeometry.nearestIndex(for: progress, count: options.count)
    }

    private var orderedTabFrames: [CGRect] {
        guard tabFrames.count == options.count else { return [] }
        return options.indices.compactMap { tabFrames[$0] }
    }

    private var indicatorFrame: EditorialUnderlineFrame? {
        EditorialUnderlineGeometry.indicatorFrame(
            tabFrames: orderedTabFrames,
            progress: progress,
            reduceMotion: reduceMotion
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                HStack(spacing: 22) {
                    ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                        let isSelected = option.id == selectedID
                        let isVisuallyActive = index == activeVisualIndex
                        Button {
                            onSelect(option)
                        } label: {
                            HStack(spacing: 5) {
                                if let systemImage = option.systemImage {
                                    Image(systemName: systemImage)
                                        .font(.caption.weight(.semibold))
                                }
                                Text(option.title)
                                    .font(.subheadline.weight(isVisuallyActive ? .bold : .semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(isVisuallyActive ? .primary : .secondary)
                            .padding(.top, 8)
                            .padding(.bottom, 11)
                            .frame(minHeight: 44, alignment: .bottom)
                            .contentShape(.rect)
                            .onGeometryChange(for: CGRect.self) { proxy in
                                proxy.frame(in: .named(coordinateSpaceName))
                            } action: { newFrame in
                                if tabFrames[index] != newFrame {
                                    tabFrames[index] = newFrame
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                        .accessibilityValue(isSelected ? "已选中" : "未选中")
                        .accessibilityIdentifier(option.accessibilityIdentifier)
                    }

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, horizontalPadding)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(Color.primary.opacity(colorSchemeContrast == .increased ? 0.22 : 0.10))
                        .frame(height: 0.5)
                        .padding(.horizontal, horizontalPadding)
                }

                if let indicatorFrame {
                    Capsule()
                        .fill(Color.primary)
                        .frame(
                            width: indicatorFrame.width,
                            height: colorSchemeContrast == .increased ? 3.2 : 2.75
                        )
                        .offset(x: indicatorFrame.minX)
                        .allowsHitTesting(false)
                }
            }
            .coordinateSpace(name: coordinateSpaceName)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(containerIdentifier)
    }
}
