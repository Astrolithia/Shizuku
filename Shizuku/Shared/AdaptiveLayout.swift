import CoreGraphics
import SwiftUI

/// Adaptive layout geometry driven by the current content pane width and size class
/// (matching Shiori's iPad layout discipline rather than hardcoding device orientation).
struct ShizukuGridLayout: Equatable, Sendable {
    let columns: Int
    let columnSpacing: CGFloat
    let rowSpacing: CGFloat
    let horizontalPadding: CGFloat

    init(
        paneWidth: CGFloat,
        isRegularWidth: Bool,
        compactColumns: Int = 2,
        regularColumnOverride: Int? = nil,
        isAccessibilitySize: Bool = false
    ) {
        if isAccessibilitySize {
            columns = 1
            columnSpacing = 10
            rowSpacing = 12
            horizontalPadding = isRegularWidth ? 24 : 14
            return
        }

        guard isRegularWidth else {
            columns = max(1, compactColumns)
            columnSpacing = 10
            rowSpacing = 12
            horizontalPadding = 14
            return
        }

        let automaticColumns: Int
        switch paneWidth {
        case 1080...:
            automaticColumns = 5
        case 800...:
            automaticColumns = 4
        case 600...:
            automaticColumns = 3
        default:
            automaticColumns = max(1, compactColumns)
        }

        if let override = regularColumnOverride, override > 0, paneWidth >= 600 {
            columns = min(max(override, 2), 6)
        } else {
            columns = automaticColumns
        }

        if columns >= 4 {
            columnSpacing = 12
            rowSpacing = 12
            horizontalPadding = paneWidth >= 1080 ? 24 : 22
        } else if columns == 3 {
            columnSpacing = 10
            rowSpacing = 12
            horizontalPadding = 20
        } else {
            columnSpacing = 10
            rowSpacing = 12
            horizontalPadding = 14
        }
    }

    /// Mirrors Shiori's `MobileMangaDetailView` threshold for two-column wide detail.
    static func usesSplitDetail(paneWidth: CGFloat, isRegularWidth: Bool, isAccessibilitySize: Bool) -> Bool {
        isRegularWidth && paneWidth >= 860 && !isAccessibilitySize
    }

    /// Mirrors Shiori's `MobileLibraryView` threshold for wide cinema hero layout.
    static func usesWideHero(paneWidth: CGFloat, isRegularWidth: Bool) -> Bool {
        isRegularWidth && paneWidth >= 680
    }

    /// Adaptive card columns for Spotlight articles, Novel feeds, and User search cards.
    static func cardListColumns(paneWidth: CGFloat, isRegularWidth: Bool, isAccessibilitySize: Bool) -> Int {
        guard isRegularWidth, !isAccessibilitySize else { return 1 }
        if paneWidth >= 1120 { return 3 }
        if paneWidth >= 700 { return 2 }
        return 1
    }

    /// Adaptive tag tile columns on Search discovery landing.
    static func trendingTopicColumns(paneWidth: CGFloat, isRegularWidth: Bool, isAccessibilitySize: Bool) -> Int {
        if isAccessibilitySize { return 1 }
        guard isRegularWidth else { return 2 }
        if paneWidth >= 1020 { return 4 }
        if paneWidth >= 680 { return 3 }
        return 2
    }
}

/// Novel reading column mode preference for iPadOS / wide windows.
enum NovelColumnMode: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case automatic = "自动"
    case single = "单栏"
    case double = "双栏"

    var id: String { rawValue }
}

/// Replicates Shiori's iPad book spread geometry (`MobileNovelBookLayout`):
/// 6.15% outer margins and 6.6% central gutter in landscape double-column mode,
/// falling back cleanly to centered single-column in portrait or narrow Split View.
struct ShizukuNovelBookLayout: Equatable, Sendable {
    static let automaticMinWidth: CGFloat = 780
    static let automaticMinHeight: CGFloat = 500
    static let maxSingleColumnWidth: CGFloat = 704
    static let maxDoubleColumnWidth: CGFloat = 560

    let columns: Int
    let outerHorizontalPadding: CGFloat
    let columnGap: CGFloat
    let columnWidth: CGFloat

    init(
        viewport: CGSize,
        preferred: NovelColumnMode,
        fontSize: CGFloat,
        isRegularWidth: Bool,
        isAccessibilitySize: Bool = false
    ) {
        let width = max(1, viewport.width)
        let height = max(1, viewport.height)

        guard isRegularWidth, !isAccessibilitySize else {
            columns = 1
            outerHorizontalPadding = 20
            columnGap = 0
            columnWidth = max(1, width - 40)
            return
        }

        let outer = min(width / 5, max(20, (width * 0.0615).rounded()))
        let gutter = (width * 0.066).rounded()
        let availableDouble = max(1, width - 2 * outer - gutter)
        let candidateDoubleWidth = floor(min(Self.maxDoubleColumnWidth, availableDouble / 2))
        let minReadableDoubleWidth = max(220, fontSize * 11)
        let canFitTwo = candidateDoubleWidth >= minReadableDoubleWidth

        let isWideLandscape = width >= Self.automaticMinWidth
            && width > height
            && height >= Self.automaticMinHeight
        let wantsTwo = preferred == .double || (preferred == .automatic && isWideLandscape)

        if wantsTwo && canFitTwo {
            columns = 2
            columnGap = gutter
            columnWidth = candidateDoubleWidth
            outerHorizontalPadding = max(outer, floor((width - 2 * candidateDoubleWidth - gutter) / 2))
        } else {
            columns = 1
            columnGap = 0
            let singleAvailable = max(1, width - 2 * outer)
            let resolvedWidth = floor(min(Self.maxSingleColumnWidth, singleAvailable))
            columnWidth = max(1, resolvedWidth)
            outerHorizontalPadding = max(20, floor((width - columnWidth) / 2))
        }
    }
}
