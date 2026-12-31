import Foundation
import Testing
@testable import Shizuku

@Suite("搜索热门预览与正文去重")
struct SearchDeduplicationTests {
    private static func makeWork(
        id: Int,
        title: String? = nil,
        type: String = "illust",
        bookmarks: Int = 100
    ) -> Artwork {
        Artwork(
            id: id,
            media: .asset("midsummer"),
            title: title ?? "作品 \(id)",
            type: type,
            artist: "画师 \(id)",
            date: "2026-07-27",
            tags: ["星空"],
            totalBookmarks: bookmarks
        )
    }

    @Test("完全重复、部分重叠、无重叠与顺序保留")
    func overlapScenariosPreserveOrderAndPreventDuplicates() {
        let deduplicator = SearchResultDeduplicator()
        let next = URL(string: "https://app-api.pixiv.net/v1/search/illust?offset=30")!

        // 1. 完全重复（无后续页）：不误报无结果，标记全部在预览中
        let w1 = Self.makeWork(id: 1)
        let w2 = Self.makeWork(id: 2)
        let completeOverlap = deduplicator.makeInitialSnapshot(
            rawPreview: [w1, w2],
            firstPage: FeedPage(works: [w2, w1], nextURL: nil),
            showPopularPreview: true
        )
        #expect(completeOverlap.popularPreview.map(\.id) == [1, 2])
        #expect(completeOverlap.results.isEmpty)
        #expect(completeOverlap.hasPopularPreview)
        #expect(completeOverlap.allResultsInPreview)
        #expect(!completeOverlap.isCompletelyEmpty)

        // 2. 部分重叠：正文剔除预览 ID 与批内重复，严格保留原有顺序与分页
        let w3 = Self.makeWork(id: 3)
        let w4 = Self.makeWork(id: 4)
        let partialOverlap = deduplicator.makeInitialSnapshot(
            rawPreview: [w1, w2, w1],
            firstPage: FeedPage(works: [w2, w3, w1, w4, w3], nextURL: next),
            showPopularPreview: true
        )
        #expect(partialOverlap.popularPreview.map(\.id) == [1, 2])
        #expect(partialOverlap.results.map(\.id) == [3, 4])
        #expect(partialOverlap.nextURL == next)

        // 3. 无重叠：预览与正文完整保留
        let disjoint = deduplicator.makeInitialSnapshot(
            rawPreview: [w1, w2],
            firstPage: FeedPage(works: [w3, w4], nextURL: next),
            showPopularPreview: true
        )
        #expect(disjoint.popularPreview.map(\.id) == [1, 2])
        #expect(disjoint.results.map(\.id) == [3, 4])
        #expect(disjoint.nextURL == next)
    }

    @Test("关闭热门预览或无有效预览时自动隐藏且正文不丢项")
    func disabledOrEmptyPreviewHidesSectionWithoutDroppingResults() {
        let deduplicator = SearchResultDeduplicator()
        let illust1 = Self.makeWork(id: 11, type: "illust")
        let manga2 = Self.makeWork(id: 12, type: "manga")
        let manga3 = Self.makeWork(id: 13, type: "manga")

        // 关闭热门预览：原本重复的作品完整回到正文
        let disabled = deduplicator.makeInitialSnapshot(
            rawPreview: [illust1, manga2],
            firstPage: FeedPage(works: [illust1, manga2, manga3], nextURL: nil),
            showPopularPreview: false
        )
        #expect(!disabled.hasPopularPreview)
        #expect(disabled.results.map(\.id) == [11, 12, 13])

        // 预览在过滤后为空：自动隐藏预览区，正文保留筛选结果
        let filteredOutPreview = deduplicator.makeInitialSnapshot(
            rawPreview: [illust1],
            firstPage: FeedPage(works: [illust1, manga2, manga3], nextURL: nil),
            showPopularPreview: true,
            matchesFilter: { $0.type == "manga" }
        )
        #expect(!filteredOutPreview.hasPopularPreview)
        #expect(filteredOutPreview.results.map(\.id) == [12, 13])

        // 预览与正文均为空且无后续页：报告空状态
        let trulyEmpty = deduplicator.makeInitialSnapshot(
            rawPreview: [],
            firstPage: .empty,
            showPopularPreview: true
        )
        #expect(trulyEmpty.isCompletelyEmpty)
        #expect(!trulyEmpty.allResultsInPreview)
    }

    @Test("热门预览超出展示上限时，被截断项不会从正文中丢失")
    func truncatedPreviewItemsRemainEligibleInResults() {
        let deduplicator = SearchResultDeduplicator(maxPreviewCount: 2)
        let works = (1...5).map { Self.makeWork(id: $0) }

        let snapshot = deduplicator.makeInitialSnapshot(
            rawPreview: Array(works[0..<4]),
            firstPage: FeedPage(works: works, nextURL: nil),
            showPopularPreview: true
        )
        #expect(snapshot.popularPreview.map(\.id) == [1, 2])
        #expect(snapshot.results.map(\.id) == [3, 4, 5])
    }

    @Test("首批去重后为空但有后续页时自动翻页补齐，且分页继续按预览与正文去重")
    func autoAdvancesWhenFirstBatchBecomesEmptyAfterDeduplication() async throws {
        let deduplicator = SearchResultDeduplicator()
        let p2URL = URL(string: "https://app-api.pixiv.net/v1/search/illust?offset=30")!
        let p3URL = URL(string: "https://app-api.pixiv.net/v1/search/illust?offset=60")!
        let p4URL = URL(string: "https://app-api.pixiv.net/v1/search/illust?offset=90")!
        let p5URL = URL(string: "https://app-api.pixiv.net/v1/search/illust?offset=120")!

        let w1 = Self.makeWork(id: 1)
        let w2 = Self.makeWork(id: 2)
        let w3 = Self.makeWork(id: 3)
        let w4 = Self.makeWork(id: 4)
        let w5 = Self.makeWork(id: 5)

        var fetchedURLs: [URL] = []
        let pages: [URL: FeedPage] = [
            p2URL: FeedPage(works: [w2, w1], nextURL: p3URL),
            p3URL: FeedPage(works: [w1, w3, w4], nextURL: p4URL),
            p4URL: FeedPage(works: [w1, w3], nextURL: p5URL),
            p5URL: FeedPage(works: [w2, w4, w5], nextURL: nil)
        ]

        let initial = try await deduplicator.resolveInitialSnapshot(
            rawPreview: [w1, w2],
            firstPage: FeedPage(works: [w1, w2], nextURL: p2URL),
            showPopularPreview: true
        ) { url in
            fetchedURLs.append(url)
            return pages[url] ?? .empty
        }

        #expect(fetchedURLs == [p2URL, p3URL])
        #expect(initial.pagingErrorMessage == nil)
        #expect(initial.snapshot.popularPreview.map(\.id) == [1, 2])
        #expect(initial.snapshot.results.map(\.id) == [3, 4])
        #expect(initial.snapshot.nextURL == p4URL)

        // 继续翻页：p4 全重复，自动跨越到 p5 拉取新作品 w5，并跳过预览中的 w2 和正文中已有的 w4
        let (paged, addedCount) = try await deduplicator.loadNextNonEmptyPage(
            from: initial.snapshot
        ) { url in
            fetchedURLs.append(url)
            return pages[url] ?? .empty
        }

        #expect(fetchedURLs == [p2URL, p3URL, p4URL, p5URL])
        #expect(addedCount == 1)
        #expect(paged.popularPreview.map(\.id) == [1, 2])
        #expect(paged.results.map(\.id) == [3, 4, 5])
        #expect(paged.nextURL == nil)
    }

    @Test("自动翻页遇到网络错误时保留热门预览与分页游标，并防护重复 nextURL 死循环")
    func handlesAutoAdvanceErrorAndCycleSafely() async throws {
        struct TransientError: LocalizedError {
            var errorDescription: String? { "临时网络中断" }
        }

        let deduplicator = SearchResultDeduplicator()
        let p2URL = URL(string: "https://app-api.pixiv.net/v1/search/illust?offset=30")!
        let w1 = Self.makeWork(id: 1)

        // 网络失败时保留热门预览和 nextURL
        let errored = try await deduplicator.resolveInitialSnapshot(
            rawPreview: [w1],
            firstPage: FeedPage(works: [w1], nextURL: p2URL),
            showPopularPreview: true
        ) { _ in
            throw TransientError()
        }
        #expect(errored.snapshot.popularPreview.map(\.id) == [1])
        #expect(errored.snapshot.results.isEmpty)
        #expect(errored.snapshot.nextURL == p2URL)
        #expect(errored.pagingErrorMessage == "临时网络中断")

        // 服务端返回相同 nextURL 时停止循环并清除游标
        var callCount = 0
        let cyclic = try await deduplicator.resolveInitialSnapshot(
            rawPreview: [w1],
            firstPage: FeedPage(works: [w1], nextURL: p2URL),
            showPopularPreview: true
        ) { url in
            callCount += 1
            return FeedPage(works: [w1], nextURL: url)
        }
        #expect(callCount == 1)
        #expect(cyclic.snapshot.nextURL == nil)
        #expect(cyclic.snapshot.allResultsInPreview)
    }

    @Test("离线搜索与热门预览遵循一致筛选与排序规则")
    @MainActor
    func offlineSearchAndPopularPreviewRespectFiltersAndSort() async throws {
        let auth = AuthSession(credentialStore: InMemoryCredentialStore())
        let defaults = UserDefaults(suiteName: "Shizuku.SearchDedupTests.\(UUID().uuidString)")!
        let library = Library(
            catalog: SampleCatalog(),
            auth: auth,
            api: PixivAPIClient(tokenProvider: { "" }, tokenRefresher: { "" }),
            defaults: defaults
        )
        let deduplicator = SearchResultDeduplicator()

        // 1. 星空：103 为热门（1980 收藏），106 进入正文，零重复
        let starPreview = try await library.searchPopularPreview(term: "星空")
        let starPage = try await library.searchWorks(term: "星空")
        let starSnapshot = deduplicator.makeInitialSnapshot(
            rawPreview: starPreview,
            firstPage: starPage,
            showPopularPreview: true
        )
        #expect(starSnapshot.popularPreview.map(\.id) == [103])
        #expect(starSnapshot.results.map(\.id) == [106])

        // 2. 樱花：无高收藏热门预览，预览区应隐藏，正文保留 104、111
        let sakuraPreview = try await library.searchPopularPreview(term: "樱花")
        let sakuraPage = try await library.searchWorks(term: "樱花")
        let sakuraSnapshot = deduplicator.makeInitialSnapshot(
            rawPreview: sakuraPreview,
            firstPage: sakuraPage,
            showPopularPreview: true
        )
        #expect(!sakuraSnapshot.hasPopularPreview)
        #expect(sakuraSnapshot.results.map(\.id) == [104, 111])

        // 3. 切换筛选（收藏门槛 10000+）：热门预览同样遵守门槛，不泄露未达标作品
        var highThreshold = PixivSearchOptions()
        highThreshold.bookmarkThreshold = .tenThousand
        let filteredPreview = try await library.searchPopularPreview(term: "海边", options: highThreshold)
        let filteredPage = try await library.searchWorks(term: "海边", options: highThreshold)
        #expect(filteredPreview.isEmpty)
        #expect(filteredPage.works.isEmpty)

        // 4. 切换排序（最早优先）+ 关闭热门预览：顺序严格按排序生效
        var oldestNoPreview = PixivSearchOptions()
        oldestNoPreview.sort = .oldest
        oldestNoPreview.showPopularPreview = false
        let oldestPage = try await library.searchWorks(term: "海边", options: oldestNoPreview)
        let oldestSnapshot = deduplicator.makeInitialSnapshot(
            rawPreview: [],
            firstPage: oldestPage,
            showPopularPreview: oldestNoPreview.showPopularPreview
        )
        #expect(!oldestSnapshot.hasPopularPreview)
        #expect(oldestSnapshot.results.map(\.id) == [112, 108, 106, 103, 101])
    }
}
