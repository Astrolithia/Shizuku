import Foundation
import Testing
import UIKit
@testable import Shizuku

@Suite("作品详情简介截断、链接保留与多页语义一致性")
struct ArtworkDetailTests {
    @Test("高度截断判定：不足、刚好与超过阈值边界行为准确")
    func heightTruncationBoundaries() {
        #expect(CaptionTruncationEvaluator.isTruncated(fullHeight: 54, collapsedHeight: 54) == false)
        #expect(CaptionTruncationEvaluator.isTruncated(fullHeight: 54.6, collapsedHeight: 54.0) == false)
        #expect(CaptionTruncationEvaluator.isTruncated(fullHeight: 72, collapsedHeight: 54) == true)
        #expect(CaptionTruncationEvaluator.isTruncated(fullHeight: 0, collapsedHeight: 0) == false)
        #expect(CaptionTruncationEvaluator.shouldShowToggle(isTruncated: false) == false)
        #expect(CaptionTruncationEvaluator.shouldShowToggle(isTruncated: true) == true)
    }

    @Test("文本行数实测：不足四行、短文带换行、刚好四行不截断；超过四行才截断")
    func lineCountCoversShortNewlinesExactFourAndOverflow() {
        let font = UIFont.systemFont(ofSize: 15)
        let portraitWidth: CGFloat = 350

        // 1. 不足四行（1 行短文）
        let oneLine = NSAttributedString(string: "放学后的橘红色街道与电线剪影。")
        #expect(CaptionTruncationEvaluator.measureLineCount(text: oneLine, maxWidth: portraitWidth, defaultFont: font) == 1)
        #expect(CaptionTruncationEvaluator.isTruncated(text: oneLine, maxWidth: portraitWidth, lineLimit: 4, defaultFont: font) == false)

        // 2. 短文带换行（3 行，旧启发式会因含 \n 误显示展开，新逻辑不截断）
        let shortWithNewlines = NSAttributedString(string: "第一行短句\n第二行短句\n第三行短句")
        #expect(CaptionTruncationEvaluator.measureLineCount(text: shortWithNewlines, maxWidth: portraitWidth, defaultFont: font) == 3)
        #expect(CaptionTruncationEvaluator.isTruncated(text: shortWithNewlines, maxWidth: portraitWidth, lineLimit: 4, defaultFont: font) == false)

        // 3. 刚好四行
        let exactFour = NSAttributedString(string: "第一行\n第二行\n第三行\n第四行")
        #expect(CaptionTruncationEvaluator.measureLineCount(text: exactFour, maxWidth: portraitWidth, defaultFont: font) == 4)
        #expect(CaptionTruncationEvaluator.isTruncated(text: exactFour, maxWidth: portraitWidth, lineLimit: 4, defaultFont: font) == false)

        // 4. 超过四行（5 行）
        let fiveLines = NSAttributedString(string: "第一行\n第二行\n第三行\n第四行\n第五行")
        #expect(CaptionTruncationEvaluator.measureLineCount(text: fiveLines, maxWidth: portraitWidth, defaultFont: font) == 5)
        #expect(CaptionTruncationEvaluator.isTruncated(text: fiveLines, maxWidth: portraitWidth, lineLimit: 4, defaultFont: font) == true)
    }

    @Test("大字号与旋转宽度变化能动态改变截断判定")
    func dynamicTypeAndRotationWidthUpdateTruncation() {
        let caption = NSAttributedString(
            string: "日落之后到入夜之前的蓝色时刻，天际线与海面之间短暂出现深钴蓝与暖橘色交织的渐变，记录海风吹过堤岸的反光层次与灯塔初亮的微光变化。"
        )
        let normalFont = UIFont.systemFont(ofSize: 15)
        let accessibilityFont = UIFont.systemFont(ofSize: 28)

        // 标准字号 + 竖屏宽度（350pt）：<= 4 行不截断
        let normalPortraitLines = CaptionTruncationEvaluator.measureLineCount(
            text: caption,
            maxWidth: 350,
            defaultFont: normalFont
        )
        #expect(normalPortraitLines <= 4)
        #expect(CaptionTruncationEvaluator.isTruncated(text: caption, maxWidth: 350, lineLimit: 4, defaultFont: normalFont) == false)

        // 辅助大字号（28pt）+ 竖屏宽度（350pt）：超过 4 行触发截断
        let axPortraitLines = CaptionTruncationEvaluator.measureLineCount(
            text: caption,
            maxWidth: 350,
            defaultFont: accessibilityFont
        )
        #expect(axPortraitLines > 4)
        #expect(CaptionTruncationEvaluator.isTruncated(text: caption, maxWidth: 350, lineLimit: 4, defaultFont: accessibilityFont) == true)

        // 旋转横屏宽画布（760pt）+ 辅助大字号：变宽后重新容纳进 <= 4 行，取消截断
        let axLandscapeLines = CaptionTruncationEvaluator.measureLineCount(
            text: caption,
            maxWidth: 760,
            defaultFont: accessibilityFont
        )
        #expect(axLandscapeLines <= 4)
        #expect(CaptionTruncationEvaluator.isTruncated(text: caption, maxWidth: 760, lineLimit: 4, defaultFont: accessibilityFont) == false)
    }

    @Test("HTML 简介解析保留 HTTPS 链接并裁剪尾随空换行")
    func htmlParserPreservesLinksAndTrimsTrailingNewlines() throws {
        let html = "第一行说明<br />查看 <a href=\"https://www.pixiv.net/\">Pixiv 主页</a><br />"
        let attributed = try #require(PixivHTMLParser.attributedCaption(from: html))
        let plain = String(attributed.characters)

        #expect(plain == "第一行说明\n查看 Pixiv 主页")
        #expect(!plain.hasSuffix("\n"))

        let links = attributed.runs.compactMap(\.link)
        #expect(links == [URL(string: "https://www.pixiv.net/")!])
    }

    @Test("详情页与全屏查看器的多页选中提示和辅助功能语义保持一致")
    func multiPageSelectionSemanticsMatchAcrossDetailAndViewer() {
        #expect(ArtworkPageSelectionSemantics.indicatorLabel(page: 0, total: 3) == "1 / 3")
        #expect(ArtworkPageSelectionSemantics.indicatorLabel(page: 2, total: 3) == "3 / 3")
        #expect(ArtworkPageSelectionSemantics.indicatorAccessibilityValue(page: 1, total: 3) == "第 2 页，共 3 页")
        #expect(ArtworkPageSelectionSemantics.heroAccessibilityValue(page: 1, total: 3) == "第 2 页，共 3 页")

        #expect(ArtworkPageSelectionSemantics.thumbnailAccessibilityLabel(page: 1, total: 3) == "第 2 页，共 3 页")
        #expect(ArtworkPageSelectionSemantics.thumbnailAccessibilityValue(isSelected: true) == "已选中")
        #expect(ArtworkPageSelectionSemantics.thumbnailAccessibilityValue(isSelected: false) == "未选中")
        #expect(ArtworkPageSelectionSemantics.thumbnailAccessibilityHint(page: 1, isSelected: true) == "当前展示页")
        #expect(ArtworkPageSelectionSemantics.thumbnailAccessibilityHint(page: 2, isSelected: false) == "轻点切换到第 3 页")
    }
}
