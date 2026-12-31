import CoreGraphics
import Testing
@testable import Shizuku

@Suite("iPad 自适应布局规则")
struct AdaptiveLayoutTests {
    @Test("瀑布流列数随实际内容区宽度阶梯适配")
    func waterfallColumnsFollowPaneWidth() {
        let fullWidth = ShizukuGridLayout(paneWidth: 1194, isRegularWidth: true)
        #expect(fullWidth.columns == 5)
        #expect(fullWidth.columnSpacing == 12)
        #expect(fullWidth.horizontalPadding == 24)

        let withSidebar = ShizukuGridLayout(paneWidth: 920, isRegularWidth: true)
        #expect(withSidebar.columns == 4)
        #expect(withSidebar.columnSpacing == 12)

        let portraitPad = ShizukuGridLayout(paneWidth: 740, isRegularWidth: true)
        #expect(portraitPad.columns == 3)
        #expect(portraitPad.columnSpacing == 10)

        let splitNarrow = ShizukuGridLayout(paneWidth: 460, isRegularWidth: true, compactColumns: 2)
        #expect(splitNarrow.columns == 2)
    }

    @Test("iPhone 与无障碍大字号保持预期列数")
    func compactAndAccessibilityFallback() {
        let phone = ShizukuGridLayout(paneWidth: 393, isRegularWidth: false, compactColumns: 2)
        #expect(phone.columns == 2)
        #expect(phone.columnSpacing == 10)
        #expect(phone.horizontalPadding == 14)

        let phoneThree = ShizukuGridLayout(paneWidth: 393, isRegularWidth: false, compactColumns: 3)
        #expect(phoneThree.columns == 3)

        let a11yPad = ShizukuGridLayout(paneWidth: 1194, isRegularWidth: true, isAccessibilitySize: true)
        #expect(a11yPad.columns == 1)
    }

    @Test("用户手动列数覆盖仅作用于宽屏常规容器")
    func regularColumnOverrideRespectsBounds() {
        let overridden = ShizukuGridLayout(paneWidth: 960, isRegularWidth: true, regularColumnOverride: 5)
        #expect(overridden.columns == 5)

        let narrowIgnored = ShizukuGridLayout(paneWidth: 480, isRegularWidth: true, compactColumns: 2, regularColumnOverride: 5)
        #expect(narrowIgnored.columns == 2)
    }

    @Test("详情分栏与宽屏 Hero 断点符合规范")
    func detailSplitAndWideHeroBreakpoints() {
        #expect(ShizukuGridLayout.usesSplitDetail(paneWidth: 900, isRegularWidth: true, isAccessibilitySize: false))
        #expect(!ShizukuGridLayout.usesSplitDetail(paneWidth: 820, isRegularWidth: true, isAccessibilitySize: false))
        #expect(!ShizukuGridLayout.usesSplitDetail(paneWidth: 1100, isRegularWidth: true, isAccessibilitySize: true))
        #expect(!ShizukuGridLayout.usesSplitDetail(paneWidth: 900, isRegularWidth: false, isAccessibilitySize: false))

        #expect(ShizukuGridLayout.usesWideHero(paneWidth: 700, isRegularWidth: true))
        #expect(!ShizukuGridLayout.usesWideHero(paneWidth: 500, isRegularWidth: true))
        #expect(!ShizukuGridLayout.usesWideHero(paneWidth: 700, isRegularWidth: false))
    }

    @Test("小说阅读器横屏自动双栏、竖屏与窄窗回落单栏")
    func novelBookLayoutMatchesShioriMargins() {
        let landscape = ShizukuNovelBookLayout(
            viewport: CGSize(width: 1194, height: 834),
            preferred: .automatic,
            fontSize: 18,
            isRegularWidth: true
        )
        #expect(landscape.columns == 2)
        #expect(landscape.columnGap == (1194 * 0.066).rounded())
        #expect(landscape.outerHorizontalPadding >= (1194 * 0.0615).rounded())

        let portrait = ShizukuNovelBookLayout(
            viewport: CGSize(width: 834, height: 1194),
            preferred: .automatic,
            fontSize: 18,
            isRegularWidth: true
        )
        #expect(portrait.columns == 1)
        #expect(portrait.columnWidth <= ShizukuNovelBookLayout.maxSingleColumnWidth)

        let forcedSingle = ShizukuNovelBookLayout(
            viewport: CGSize(width: 1194, height: 834),
            preferred: .single,
            fontSize: 18,
            isRegularWidth: true
        )
        #expect(forcedSingle.columns == 1)

        let narrowSplit = ShizukuNovelBookLayout(
            viewport: CGSize(width: 440, height: 834),
            preferred: .double,
            fontSize: 18,
            isRegularWidth: true
        )
        #expect(narrowSplit.columns == 1)
    }
}
