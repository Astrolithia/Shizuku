import Foundation
import Testing
@testable import Shizuku

@Suite("M6 设置中心、本地记录、内容过滤与多账号")
struct M6SettingsAndFilterTests {
    @Test("外观、主题色、画质设置持久化与分级/本地屏蔽策略评估")
    @MainActor
    func settingsPersistenceAndFiltering() {
        let suiteName = "Shizuku.M6Settings.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let settings = AppSettings(defaults: defaults)

        settings.appearance = .dark
        settings.accentColor = .shizukuBlue
        settings.imageQuality = .dataSaver
        settings.r18Policy = .blur
        settings.r18GPolicy = .hide
        settings.aiPolicy = .blur
        settings.addBlockedTag("剧透")
        settings.blockArtist(id: 404, name: "BlockedArtist")
        settings.blockArtwork(id: 909)

        let reloaded = AppSettings(defaults: defaults)
        #expect(reloaded.appearance == .dark)
        #expect(reloaded.accentColor == .shizukuBlue)
        #expect(reloaded.imageQuality == .dataSaver)
        #expect(reloaded.r18Policy == .blur)
        #expect(reloaded.r18GPolicy == .hide)
        #expect(reloaded.aiPolicy == .blur)
        #expect(reloaded.totalBlockedRulesCount == 3)

        let normalWork = Artwork(id: 1, image: "midsummer", title: "Normal", artist: "青井", date: "", tags: ["夏天"])
        let r18Work = Artwork(id: 2, media: .asset("midsummer"), title: "R18", artist: "青井", date: "", tags: [], xRestrict: 1)
        let r18GWork = Artwork(id: 3, media: .asset("midsummer"), title: "R18G", artist: "青井", date: "", tags: [], xRestrict: 2)
        let aiWork = Artwork(id: 4, media: .asset("midsummer"), title: "AI", artist: "青井", date: "", tags: [], aiType: 2)
        let taggedBlock = Artwork(id: 5, image: "midsummer", title: "Tagged", artist: "青井", date: "", tags: ["剧透"])
        let artistBlock = Artwork(id: 6, media: .asset("midsummer"), title: "Artist", artist: "BlockedArtist", artistID: 404, date: "", tags: [])
        let directBlock = Artwork(id: 909, image: "midsummer", title: "Direct", artist: "青井", date: "", tags: [])

        #expect(reloaded.decision(for: normalWork) == .visible)
        #expect(reloaded.decision(for: r18Work) == .blurred(reason: "R-18"))
        #expect(reloaded.decision(for: r18GWork) == .hidden)
        #expect(reloaded.decision(for: aiWork) == .blurred(reason: "AI"))
        #expect(reloaded.decision(for: taggedBlock) == .hidden)
        #expect(reloaded.decision(for: artistBlock) == .hidden)
        #expect(reloaded.decision(for: directBlock) == .hidden)

        let visible = reloaded.visibleWorks(from: [normalWork, r18Work, r18GWork, aiWork, taggedBlock, artistBlock, directBlock])
        #expect(visible.map(\.id) == [1, 2, 4])
    }

    @Test("浏览历史去重持久化与下载任务状态流转")
    @MainActor
    func browsingHistoryAndDownloads() {
        let suiteName = "Shizuku.M6Records.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let store = LocalRecordsStore(defaults: defaults)
        let catalog = SampleCatalog()

        store.recordVisit(catalog.works[0])
        store.recordVisit(catalog.works[1])
        store.recordVisit(catalog.works[0])
        #expect(store.history.map(\.artworkID) == [catalog.works[0].id, catalog.works[1].id])

        let taskID = store.beginDownload(for: catalog.works[0], totalCount: 3)
        #expect(store.downloads.first?.status == .running)
        store.markDownloadSucceeded(taskID: taskID, savedCount: 3)
        #expect(store.downloads.first?.status == .succeeded)
        #expect(store.downloads.first?.savedCount == 3)

        let failedID = store.beginDownload(for: catalog.works[1], totalCount: 1)
        store.markDownloadFailed(taskID: failedID, error: "权限被拒绝")
        #expect(store.downloads.first?.status == .failed)

        let reloaded = LocalRecordsStore(defaults: defaults)
        #expect(reloaded.history.count == 2)
        #expect(reloaded.downloads.count == 2)
        reloaded.clearFinishedDownloads()
        #expect(reloaded.downloads.isEmpty)
        reloaded.clearHistory()
        #expect(reloaded.history.isEmpty)
    }

    @Test("多账号凭据库兼容旧单账号存储并支持无缝切换与移除")
    @MainActor
    func multiAccountRestoreSwitchAndRemove() async throws {
        let account1 = PixivAccount(
            id: "1001",
            name: "Account One",
            account: "acc1",
            mailAddress: nil,
            isPremium: false,
            profileImageURLs: .init(small: nil, medium: nil, large: nil)
        )
        let account2 = PixivAccount(
            id: "1002",
            name: "Account Two",
            account: "acc2",
            mailAddress: nil,
            isPremium: true,
            profileImageURLs: .init(small: nil, medium: nil, large: nil)
        )

        let cred1 = StoredCredentials(
            accessToken: "tok1",
            refreshToken: "ref1",
            expirationDate: .now.addingTimeInterval(3600),
            user: account1
        )
        let cred2 = StoredCredentials(
            accessToken: "tok2",
            refreshToken: "ref2",
            expirationDate: .now.addingTimeInterval(3600),
            user: account2
        )

        let store = InMemoryCredentialStore(initial: cred1)
        try store.saveAll([cred1, cred2])

        let auth = AuthSession(credentialStore: store)
        await auth.restore()
        #expect(auth.account?.id == "1001")
        #expect(auth.savedAccounts.map(\.id) == ["1001", "1002"])

        await auth.switchAccount(id: "1002")
        #expect(auth.account?.id == "1002")
        #expect(store.load()?.user.id == "1002")

        auth.removeAccount(id: "1002")
        #expect(auth.account?.id == "1001")
        #expect(auth.savedAccounts.map(\.id) == ["1001"])
    }

    @Test("图片缓存统计与清理接口")
    func imageCacheStatsAndClear() async {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = URLCache(memoryCapacity: 1024 * 1024, diskCapacity: 0)
        let loader = PixivImageLoader(session: URLSession(configuration: config))
        let before = await loader.cacheStats()
        #expect(before.memoryCount == 0)
        await loader.clearAllCaches()
        let after = await loader.cacheStats()
        #expect(after.memoryCount == 0)
        #expect(after.memoryBytes == 0)
        #expect(after.diskBytes <= before.diskBytes)
    }
}
