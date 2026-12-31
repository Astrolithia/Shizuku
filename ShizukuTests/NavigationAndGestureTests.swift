import CoreGraphics
import Foundation
import Testing
@testable import Shizuku

@Suite("动态收藏下划线指示器、发现双击刷新与详情下拉/多页布局引擎")
struct NavigationAndGestureTests {
    @Test("编辑感下划线指示器：静止对齐、滑动弹性拉伸、越界钳制与减弱动态效果")
    func editorialUnderlineGeometryBehavior() {
        let frames = [
            CGRect(x: 16, y: 0, width: 32, height: 44),
            CGRect(x: 70, y: 0, width: 64, height: 44),
            CGRect(x: 156, y: 0, width: 78, height: 44)
        ]

        // 静止在第 0 项与第 2 项
        let atZero = EditorialUnderlineGeometry.indicatorFrame(tabFrames: frames, progress: 0)
        #expect(atZero == EditorialUnderlineFrame(minX: 16, width: 32))

        let atTwo = EditorialUnderlineGeometry.indicatorFrame(tabFrames: frames, progress: 2)
        #expect(atTwo == EditorialUnderlineFrame(minX: 156, width: 78))

        // 越界钳制
        #expect(EditorialUnderlineGeometry.indicatorFrame(tabFrames: frames, progress: -0.5) == atZero)
        #expect(EditorialUnderlineGeometry.indicatorFrame(tabFrames: frames, progress: 3.4) == atTwo)

        // 中途拖拽（progress = 0.5）：前沿延伸更快，总宽大于起点宽度
        let mid = EditorialUnderlineGeometry.indicatorFrame(tabFrames: frames, progress: 0.5)!
        #expect(mid.minX > frames[0].minX && mid.minX < frames[1].minX)
        #expect(mid.width > frames[0].width)

        // 减弱动态效果时离散吸附到最近标签，不拉伸
        let reduced = EditorialUnderlineGeometry.indicatorFrame(
            tabFrames: frames,
            progress: 0.6,
            reduceMotion: true
        )
        #expect(reduced == EditorialUnderlineFrame(minX: 70, width: 64))

        // 最近索引
        #expect(EditorialUnderlineGeometry.nearestIndex(for: 0.49, count: 3) == 0)
        #expect(EditorialUnderlineGeometry.nearestIndex(for: 0.51, count: 3) == 1)
        #expect(EditorialUnderlineGeometry.nearestIndex(for: 5.0, count: 3) == 2)
        #expect(EditorialUnderlineGeometry.indicatorFrame(tabFrames: [], progress: 0) == nil)
    }

    @Test("发现 Tab 双击检测：时间窗内触发、同触点去重、超窗重置且连点三次不重复触发")
    func discoverDoubleTapTrackerBehavior() {
        var tracker = DiscoverTabTapTracker(doubleTapWindow: 0.45, deduplicationWindow: 0.03)

        // 首次点击不触发
        #expect(tracker.recordDiscoverTap(at: 10.0) == false)

        // 同一物理点击在 10ms 内触发的两个回调自动去重，不误判双击
        #expect(tracker.recordDiscoverTap(at: 10.01) == false)

        // 200ms 后第二次真实点击触发回顶 + 刷新
        #expect(tracker.recordDiscoverTap(at: 10.20) == true)

        // 立即第三次点击只作为新一轮起点，不会再次连发刷新
        #expect(tracker.recordDiscoverTap(at: 10.35) == false)

        // 超过 0.45s 的慢点击不触发，而是刷新起点
        #expect(tracker.recordDiscoverTap(at: 11.00) == false)

        // 切走其他 Tab 调用 reset 后重新计时
        tracker.reset()
        #expect(tracker.recordDiscoverTap(at: 11.10) == false)
        #expect(tracker.recordDiscoverTap(at: 11.30) == true)
    }

    @Test("作品详情下拉打开大图状态机：阈值推进、连续深拉自动触发与动图禁用")
    func detailPullToViewerStateMachine() {
        // 动图或不可用时始终 idle
        #expect(
            DetailPullToViewerEngine.evaluate(pullDistance: 200, isInteracting: true, isEnabled: false) == .idle
        )
        #expect(
            DetailPullToViewerEngine.shouldOpenOnRelease(peakPullDistance: 200, isEnabled: false) == false
        )

        // 微小抖动不展示提示
        #expect(
            DetailPullToViewerEngine.evaluate(pullDistance: 10, isInteracting: true, isEnabled: true) == .idle
        )

        // 处于下拉蓄力区间
        if case let .pulling(progress) = DetailPullToViewerEngine.evaluate(
            pullDistance: 44,
            isInteracting: true,
            isEnabled: true
        ) {
            #expect(abs(progress - 0.5) < 0.01)
        } else {
            Issue.record("Expected pulling state at 44pt")
        }

        // 达到松手触发阈值
        #expect(
            DetailPullToViewerEngine.evaluate(pullDistance: 92, isInteracting: true, isEnabled: true) == .armed
        )
        #expect(
            DetailPullToViewerEngine.shouldOpenOnRelease(peakPullDistance: 92, isEnabled: true) == true
        )
        #expect(
            DetailPullToViewerEngine.shouldOpenOnRelease(peakPullDistance: 60, isEnabled: true) == false
        )

        // 持续深拉超过自动阈值，无需松手直接打开大图
        #expect(
            DetailPullToViewerEngine.evaluate(pullDistance: 160, isInteracting: true, isEnabled: true) == .triggered
        )
    }

    @Test("作品详情多页横向分页高度计算：竖图、横图、未知尺寸与视口上限合理")
    func detailHeroPagerHeightLayout() {
        // 竖图 3:4，宽 393 -> 理想高度 524，位于 [260, 624] 内
        let portrait = ArtworkDetailHeroLayout.pagerHeight(
            containerWidth: 393,
            workWidth: 1440,
            workHeight: 1920,
            viewportHeight: 852
        )
        #expect(abs(portrait - 524) < 1.0)

        // 横图 3:2，宽 393 -> 理想高度 262
        let landscape = ArtworkDetailHeroLayout.pagerHeight(
            containerWidth: 393,
            workWidth: 1500,
            workHeight: 1000,
            viewportHeight: 852
        )
        #expect(abs(landscape - 262) < 1.0)

        // 超长条漫不超过视口 74% 或 640pt 上限
        let tallStrip = ArtworkDetailHeroLayout.pagerHeight(
            containerWidth: 393,
            workWidth: 600,
            workHeight: 4000,
            viewportHeight: 852
        )
        #expect(tallStrip <= 640 && tallStrip >= 500)

        // 未知尺寸使用默认 3:4 比例
        #expect(ArtworkDetailHeroLayout.clampedAspectRatio(width: 0, height: 0) == 0.75)
    }
}
