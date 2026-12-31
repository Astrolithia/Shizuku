import SwiftUI
import UIKit

// MARK: - Caption Truncation Evaluator

enum CaptionTruncationEvaluator {
    static let defaultLineLimit = 4
    static let defaultHeightTolerance: CGFloat = 1.0

    /// Returns true only when unconstrained height exceeds the line-limited height
    /// beyond subpixel rounding tolerance.
    static func isTruncated(
        fullHeight: CGFloat,
        collapsedHeight: CGFloat,
        tolerance: CGFloat = defaultHeightTolerance
    ) -> Bool {
        guard fullHeight.isFinite, collapsedHeight.isFinite, fullHeight > 0, collapsedHeight > 0 else {
            return false
        }
        return (fullHeight - collapsedHeight) > max(0, tolerance)
    }

    static func shouldShowToggle(isTruncated: Bool) -> Bool {
        isTruncated
    }

    /// Exact TextKit measurement helper for unit tests and deterministic verification
    /// across line counts (<4, ==4, >4), newlines, Dynamic Type fonts, and width changes.
    static func measureLineCount(
        text: NSAttributedString,
        maxWidth: CGFloat,
        defaultFont: UIFont = .preferredFont(forTextStyle: .subheadline)
    ) -> Int {
        guard maxWidth > 0, text.length > 0 else { return 0 }
        let mutable = NSMutableAttributedString(attributedString: text)
        mutable.enumerateAttribute(.font, in: NSRange(location: 0, length: mutable.length)) { value, range, _ in
            if value == nil {
                mutable.addAttribute(.font, value: defaultFont, range: range)
            }
        }

        let storage = NSTextStorage(attributedString: mutable)
        let layoutManager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: maxWidth, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.maximumNumberOfLines = 0
        layoutManager.addTextContainer(container)
        storage.addLayoutManager(layoutManager)
        layoutManager.ensureLayout(for: container)

        var lines = 0
        var index = 0
        let glyphCount = layoutManager.numberOfGlyphs
        while index < glyphCount {
            var lineRange = NSRange()
            layoutManager.lineFragmentRect(forGlyphAt: index, effectiveRange: &lineRange)
            lines += 1
            index = NSMaxRange(lineRange)
        }
        return lines
    }

    static func isTruncated(
        text: NSAttributedString,
        maxWidth: CGFloat,
        lineLimit: Int = defaultLineLimit,
        defaultFont: UIFont = .preferredFont(forTextStyle: .subheadline)
    ) -> Bool {
        guard lineLimit > 0 else { return false }
        return measureLineCount(text: text, maxWidth: maxWidth, defaultFont: defaultFont) > lineLimit
    }
}

// MARK: - Expandable Caption View

/// Measures exact rendered height at the current width and Dynamic Type size so
/// the expand/collapse toggle appears strictly when the caption is genuinely truncated.
/// Preserves native `.textSelection(.enabled)` and inline `AttributedString` link taps.
struct ExpandableCaptionView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let caption: AttributedString
    var collapsedLineLimit: Int = CaptionTruncationEvaluator.defaultLineLimit
    @Binding var isExpanded: Bool

    @State private var collapsedHeight: CGFloat = 0
    @State private var fullHeight: CGFloat = 0
    @State private var measuredWidth: CGFloat = 0

    private var isTruncated: Bool {
        CaptionTruncationEvaluator.isTruncated(
            fullHeight: fullHeight,
            collapsedHeight: collapsedHeight
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(caption)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(isExpanded ? nil : collapsedLineLimit)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .accessibilityIdentifier("detailCaption")
                .background {
                    // Hidden reference measurements inherit exact width, font, and Dynamic Type
                    // without intercepting touches, text selection, or link taps.
                    ZStack(alignment: .topLeading) {
                        Text(caption)
                            .font(.subheadline)
                            .lineLimit(collapsedLineLimit)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { newHeight in
                                if abs(newHeight - collapsedHeight) > 0.25 {
                                    collapsedHeight = newHeight
                                }
                            }

                        Text(caption)
                            .font(.subheadline)
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { newHeight in
                                if abs(newHeight - fullHeight) > 0.25 {
                                    fullHeight = newHeight
                                }
                            }
                    }
                    .hidden()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { newWidth in
                    let quantized = floor(newWidth)
                    if quantized > 1, abs(quantized - measuredWidth) >= 1 {
                        measuredWidth = quantized
                    }
                }

            if CaptionTruncationEvaluator.shouldShowToggle(isTruncated: isTruncated) {
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.24)) {
                        isExpanded.toggle()
                    }
                } label: {
                    Text(isExpanded ? "收起简介" : "展开全部简介")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tint)
                        .padding(.vertical, 4)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isExpanded ? "收起简介" : "展开全部简介")
                .accessibilityValue(isExpanded ? "已展开" : "已收起")
                .accessibilityHint(isExpanded ? "轻点收起作品简介" : "轻点展开查看完整作品简介")
                .accessibilityIdentifier("detailCaptionToggle")
            }
        }
        .onChange(of: isTruncated) { _, truncated in
            // If rotation or width growth makes the whole caption fit within the line limit,
            // smoothly reset expanded state so no stale collapse toggle remains.
            if !truncated && isExpanded {
                isExpanded = false
            }
        }
        .onChange(of: dynamicTypeSize) { _, _ in
            // Heights automatically refresh via onGeometryChange; keep state consistent.
            if !isTruncated && isExpanded {
                isExpanded = false
            }
        }
    }
}

// MARK: - Pull-Down Fullscreen Viewer & Hero Pager Engines

enum DetailPullToViewerState: Equatable, Sendable {
    case idle
    case pulling(progress: CGFloat)
    case armed
    case triggered
}

enum DetailPullToViewerEngine {
    static let revealThreshold: CGFloat = 18
    static let armThreshold: CGFloat = 88
    static let autoTriggerThreshold: CGFloat = 152

    static func progress(for pullDistance: CGFloat) -> CGFloat {
        guard pullDistance > 0 else { return 0 }
        return min(max(pullDistance / armThreshold, 0), 1)
    }

    static func evaluate(
        pullDistance: CGFloat,
        isInteracting: Bool,
        isEnabled: Bool
    ) -> DetailPullToViewerState {
        guard isEnabled, pullDistance > revealThreshold else {
            return .idle
        }
        if isInteracting && pullDistance >= autoTriggerThreshold {
            return .triggered
        }
        if pullDistance >= armThreshold {
            return .armed
        }
        return .pulling(progress: progress(for: pullDistance))
    }

    static func shouldOpenOnRelease(
        peakPullDistance: CGFloat,
        isEnabled: Bool
    ) -> Bool {
        isEnabled && peakPullDistance >= armThreshold
    }
}

enum ArtworkDetailHeroLayout {
    static let fallbackAspectRatio: CGFloat = 0.75
    static let minAspectRatio: CGFloat = 0.55
    static let maxAspectRatio: CGFloat = 1.85
    static let minHeight: CGFloat = 260

    static func clampedAspectRatio(width: Int, height: Int) -> CGFloat {
        guard width > 0, height > 0 else { return fallbackAspectRatio }
        let raw = CGFloat(width) / CGFloat(height)
        guard raw.isFinite, raw > 0 else { return fallbackAspectRatio }
        return min(max(raw, minAspectRatio), maxAspectRatio)
    }

    static func pagerHeight(
        containerWidth: CGFloat,
        workWidth: Int,
        workHeight: Int,
        viewportHeight: CGFloat
    ) -> CGFloat {
        let safeWidth = max(1, containerWidth)
        let aspect = clampedAspectRatio(width: workWidth, height: workHeight)
        let ideal = safeWidth / aspect
        let maxHeight = max(minHeight, min(viewportHeight * 0.74, 640))
        return min(max(ideal, minHeight), maxHeight)
    }
}

// MARK: - Unified Multi-Page Selection Cue & Accessibility Semantics

enum ArtworkPageSelectionSemantics {
    static func indicatorLabel(page: Int, total: Int) -> String {
        let safeTotal = max(1, total)
        let safePage = min(max(page, 0), safeTotal - 1)
        return "\(safePage + 1) / \(safeTotal)"
    }

    static func indicatorAccessibilityValue(page: Int, total: Int) -> String {
        let safeTotal = max(1, total)
        let safePage = min(max(page, 0), safeTotal - 1)
        return "第 \(safePage + 1) 页，共 \(safeTotal) 页"
    }

    static func heroAccessibilityValue(page: Int, total: Int) -> String {
        indicatorAccessibilityValue(page: page, total: total)
    }

    static func thumbnailAccessibilityLabel(page: Int, total: Int) -> String {
        let safeTotal = max(1, total)
        let safePage = min(max(page, 0), safeTotal - 1)
        return "第 \(safePage + 1) 页，共 \(safeTotal) 页"
    }

    static func thumbnailAccessibilityValue(isSelected: Bool) -> String {
        isSelected ? "已选中" : "未选中"
    }

    static func thumbnailAccessibilityHint(page: Int, isSelected: Bool) -> String {
        let safePage = max(0, page)
        return isSelected ? "当前展示页" : "轻点切换到第 \(safePage + 1) 页"
    }
}

/// Shared multi-page thumbnail frame used across compact detail, iPad split filmstrip,
/// and fullscreen viewer so active selection cues stay consistent on light and dark surfaces.
struct ArtworkPageThumbnailCard: View {
    let media: ArtworkMedia
    let pageNumber: Int
    let isSelected: Bool
    let size: CGSize
    let cornerRadius: CGFloat
    let onDarkSurface: Bool
    let increasedContrast: Bool

    private var activeBorderColor: Color {
        onDarkSurface ? .white : .accentColor
    }

    private var inactiveBorderColor: Color {
        if onDarkSurface {
            return .white.opacity(increasedContrast ? 0.45 : 0.24)
        }
        return .primary.opacity(increasedContrast ? 0.30 : 0.14)
    }

    private var badgeBackground: Color {
        if isSelected {
            return onDarkSurface ? .white : .accentColor
        }
        return .black.opacity(0.62)
    }

    private var badgeForeground: Color {
        if isSelected && onDarkSurface {
            return .black
        }
        return .white
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack(alignment: .bottomTrailing) {
            CroppedImage(media: media, maxPixelSize: 240)
                .frame(width: size.width, height: size.height)
                .opacity(isSelected ? 1.0 : 0.78)
                .clipShape(shape)
                .overlay {
                    if isSelected {
                        shape
                            .strokeBorder(
                                onDarkSurface ? Color.black.opacity(0.35) : Color.white.opacity(0.65),
                                lineWidth: 3.2
                            )
                        shape
                            .strokeBorder(
                                activeBorderColor,
                                lineWidth: increasedContrast ? 2.8 : 2.2
                            )
                    } else {
                        shape
                            .strokeBorder(inactiveBorderColor, lineWidth: increasedContrast ? 1.2 : 0.8)
                    }
                }

            Text("\(pageNumber)")
                .font(.caption2.bold())
                .monospacedDigit()
                .foregroundStyle(badgeForeground)
                .padding(.horizontal, size.width < 44 ? 4 : 5)
                .padding(.vertical, 2)
                .background(badgeBackground, in: .capsule)
                .padding(size.width < 44 ? 3 : 4)
        }
        .frame(width: size.width, height: size.height)
        .contentShape(shape)
    }
}
