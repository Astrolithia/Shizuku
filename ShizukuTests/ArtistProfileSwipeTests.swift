import CoreGraphics
import Foundation
import Testing
@testable import Shizuku

@Suite("作者页左右滑动切换引擎与离线漫画样本")
struct ArtistProfileSwipeTests {
    @Test("水平方向锁判定：保护左边缘与插画页右滑返回手势，且不误触纵向滚动")
    func horizontalAxisLockProtectsEdgeBackAndVerticalScroll() {
        // 左边缘右滑必须让位给系统返回手势（无论当前在哪个 tab）
        #expect(
            ArtistSwipeEngine.shouldLockHorizontal(
                velocity: CGPoint(x: 420, y: 10),
                startX: 12,
                current: .manga
            ) == false
        )

        // 在插画页（最左页）任意位置右滑让位给 iOS 26 全屏返回手势
        #expect(
            ArtistSwipeEngine.shouldLockHorizontal(
                velocity: CGPoint(x: 320, y: 20),
                startX: 180,
                current: .illust
            ) == false
        )

        // 插画页左边缘左滑仍可正常切到漫画
        #expect(
            ArtistSwipeEngine.shouldLockHorizontal(
                velocity: CGPoint(x: -420, y: 10),
                startX: 12,
                current: .illust
            ) == true
        )

        // 中部明显左滑（插画 -> 漫画）与右滑（漫画 -> 插画）应立即锁定水平轴
        #expect(
            ArtistSwipeEngine.shouldLockHorizontal(
                velocity: CGPoint(x: -320, y: 80),
                startX: 180,
                current: .illust
            ) == true
        )
        #expect(
            ArtistSwipeEngine.shouldLockHorizontal(
                velocity: CGPoint(x: 320, y: 80),
                startX: 180,
                current: .manga
            ) == true
        )

        // 纵向滚动为主时绝不截断 ScrollView
        #expect(
            ArtistSwipeEngine.shouldLockHorizontal(
                velocity: CGPoint(x: 90, y: 380),
                startX: 180,
                current: .manga
            ) == false
        )
        #expect(
            ArtistSwipeEngine.shouldLockHorizontal(
                velocity: CGPoint(x: -100, y: -120),
                startX: 180,
                current: .illust
            ) == false
        )
    }

    @Test("边界阻尼与切换阈值符合直觉：轻快滑与长距滑均可切换")
    func dampedTranslationAndCommitThresholds() {
        // 插画页向右越界带阻尼，不超过 42pt
        let bounceRight = ArtistSwipeEngine.dampedTranslation(300, current: .illust, containerWidth: 390)
        #expect(bounceRight > 0 && bounceRight <= 42)

        // 漫画页向左越界带阻尼，不低于 -42pt
        let bounceLeft = ArtistSwipeEngine.dampedTranslation(-300, current: .manga, containerWidth: 390)
        #expect(bounceLeft < 0 && bounceLeft >= -42)

        // 插画页向左有效跟手移动（1:1 跟手，上限 45% 屏宽）
        #expect(ArtistSwipeEngine.dampedTranslation(-80, current: .illust, containerWidth: 390) == -80)

        // 距离达到阈值触发切换
        #expect(
            ArtistSwipeEngine.resolvedTarget(
                current: .illust,
                translationX: -72,
                velocityX: -40,
                containerWidth: 390
            ) == .manga
        )
        // 快速轻扫即使位移较小也能凭速度切换
        #expect(
            ArtistSwipeEngine.resolvedTarget(
                current: .illust,
                translationX: -20,
                velocityX: -380,
                containerWidth: 390
            ) == .manga
        )
        // 轻微误触不切换
        #expect(
            ArtistSwipeEngine.resolvedTarget(
                current: .illust,
                translationX: -18,
                velocityX: -90,
                containerWidth: 390
            ) == .illust
        )
        // 漫画页右滑回到插画
        #expect(
            ArtistSwipeEngine.resolvedTarget(
                current: .manga,
                translationX: 70,
                velocityX: 80,
                containerWidth: 390
            ) == .illust
        )
    }

    @Test("离线模式下画师主页同时提供插画与漫画示例数据，支持无空页滑动验证")
    @MainActor
    func offlineArtistProvidesBothIllustAndMangaWorks() async throws {
        let suiteName = "shizuku.test.artist.swipe.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let auth = AuthSession(
            authService: PixivAuthService(),
            credentialStore: InMemoryCredentialStore()
        )
        let api = PixivAPIClient(
            tokenProvider: { try await auth.validAccessToken() },
            tokenRefresher: { try await auth.forceRefreshAccessToken() }
        )
        let library = Library(
            catalog: SampleCatalog(),
            auth: auth,
            api: api,
            defaults: defaults
        )
        let route = ArtistRoute(id: nil, name: "青井")

        let profile = try await library.loadArtistProfile(route: route)
        let illustPage = try await library.loadArtistWorks(route: route, type: .illust)
        let mangaPage = try await library.loadArtistWorks(route: route, type: .manga)

        #expect(profile.totalIllusts == illustPage.works.count)
        #expect(profile.totalManga == mangaPage.works.count)
        #expect(!illustPage.works.isEmpty)
        #expect(!mangaPage.works.isEmpty)
        let illustIDs = Set(illustPage.works.map { $0.id })
        let mangaIDs = Set(mangaPage.works.map { $0.id })
        #expect(illustIDs.isDisjoint(with: mangaIDs))
    }
}
