import XCTest

@MainActor
final class SmokeTests: XCTestCase {
    private func launch(reset: Bool = true) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-AppleLanguages", "(zh-Hans)"]
        if reset { app.launchArguments.append("-ResetFixtures") }
        app.launch()
        return app
    }

    func testLibraryPersistsAcrossLaunches() {
        var app = launch()
        tap(app, "openFeatured")
        tap(app, "follow")
        tap(app, "bookmark")
        app.terminate()
        app = launch(reset: false)
        tap(app, "收藏")
        tap(app, "work-101")
        XCTAssertTrue(app.buttons["follow"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["follow"].label.contains("已关注"))
        app.navigationBars.buttons.firstMatch.tap()
        tap(app, "动态")
        tap(app, "work-108")
    }

    func testRankingAndSearch() {
        let app = launch()
        tap(app, "排行")
        tap(app, "周榜")
        XCTAssertTrue(app.buttons["winner-106"].waitForExistence(timeout: 5))
        tap(app, "搜索")
        tap(app, "tag-星空")
        tap(app, "work-103")
        XCTAssertTrue(app.buttons["follow"].waitForExistence(timeout: 5))
    }

    func testAccountLoginSheetOpens() {
        let app = launch()
        tap(app, "openAccount")
        XCTAssertTrue(app.buttons["pixivOAuthLogin"].waitForExistence(timeout: 5))
        tap(app, "refreshTokenToggle")
        XCTAssertTrue(app.secureTextFields["refreshTokenField"].waitForExistence(timeout: 5))
        tap(app, "closeAccountSheet")
        XCTAssertTrue(app.buttons["openFeatured"].waitForExistence(timeout: 5))
    }

    func testMultiPageDetailAndViewer() {
        let app = launch()
        tap(app, "openFeatured")
        let detailIndicator = app.staticTexts["detailPageIndicator"]
        XCTAssertTrue(detailIndicator.waitForExistence(timeout: 5))
        XCTAssertEqual(detailIndicator.label, "1 / 3")
        XCTAssertTrue(app.staticTexts["detailCaption"].waitForExistence(timeout: 5))

        // Scroll slightly so the page preview strip is cleanly above the home indicator.
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        start.press(forDuration: 0.05, thenDragTo: end)

        tap(app, "detailPageThumb-1")
        let updatedPredicate = NSPredicate(format: "label == %@", "2 / 3")
        let expectation = XCTNSPredicateExpectation(predicate: updatedPredicate, object: detailIndicator)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed)

        tap(app, "openMultiPageViewer")
        let viewerIndicator = app.staticTexts["viewerPageIndicator"]
        XCTAssertTrue(viewerIndicator.waitForExistence(timeout: 5))
        XCTAssertEqual(viewerIndicator.label, "2 / 3")
        tap(app, "viewerCloseButton")
        XCTAssertTrue(app.buttons["follow"].waitForExistence(timeout: 5))
    }

    func testArtworkDetailCaptionTruncationAndMultiPageSemantics() {
        let app = launch()

        // 1. Work 101: short caption WITH newlines (<= 4 lines) -> no false expand button
        tap(app, "openFeatured")
        XCTAssertTrue(app.staticTexts["detailCaption"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["detailCaptionToggle"].exists)

        // Multi-page semantics on Detail -> switch to page 2 -> open Fullscreen -> switch to page 3 -> close -> synced back to Detail
        let scrollStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
        let scrollEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42))
        scrollStart.press(forDuration: 0.05, thenDragTo: scrollEnd)

        let detailThumb0 = app.buttons["detailPageThumb-0"].firstMatch
        let detailThumb1 = app.buttons["detailPageThumb-1"].firstMatch
        let detailThumb2 = app.buttons["detailPageThumb-2"].firstMatch
        XCTAssertTrue(detailThumb0.waitForExistence(timeout: 5))
        XCTAssertEqual(detailThumb0.value as? String, "已选中")
        XCTAssertEqual(detailThumb1.value as? String, "未选中")

        detailThumb1.tap()
        let selectedPredicate = NSPredicate(format: "value == %@", "已选中")
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: selectedPredicate, object: detailThumb1)], timeout: 5),
            .completed
        )

        tap(app, "openMultiPageViewer")
        let viewerIndicator = app.staticTexts["viewerPageIndicator"]
        XCTAssertTrue(viewerIndicator.waitForExistence(timeout: 5))
        XCTAssertEqual(viewerIndicator.label, "2 / 3")

        let viewerThumb1 = app.buttons["viewerPageThumb-1"].firstMatch
        let viewerThumb2 = app.buttons["viewerPageThumb-2"].firstMatch
        XCTAssertTrue(viewerThumb1.waitForExistence(timeout: 5))
        XCTAssertEqual(viewerThumb1.value as? String, "已选中")
        XCTAssertEqual(viewerThumb2.value as? String, "未选中")

        viewerThumb2.tap()
        let page3Predicate = NSPredicate(format: "label == %@", "3 / 3")
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: page3Predicate, object: viewerIndicator)], timeout: 5),
            .completed
        )
        XCTAssertEqual(viewerThumb2.value as? String, "已选中")

        // Dismiss fullscreen -> Detail should stay synced on page 3 ("3 / 3")
        tap(app, "viewerCloseButton")
        let detailIndicator = app.staticTexts["detailPageIndicator"]
        XCTAssertTrue(detailIndicator.waitForExistence(timeout: 5))
        XCTAssertEqual(detailIndicator.label, "3 / 3")
        XCTAssertEqual(detailThumb2.value as? String, "已选中")

        // 2. Navigate back and open Work 103 (caption > 4 lines with link) -> toggle expand & smooth collapse
        app.navigationBars.buttons.firstMatch.tap()
        app.swipeUp()
        tap(app, "work-103")
        XCTAssertTrue(app.staticTexts["detailCaption"].waitForExistence(timeout: 5))

        let captionToggle = app.buttons["detailCaptionToggle"].firstMatch
        XCTAssertTrue(captionToggle.waitForExistence(timeout: 5))
        XCTAssertEqual(captionToggle.label, "展开全部简介")
        let collapsedHeight = app.staticTexts["detailCaption"].frame.height

        captionToggle.tap()
        let collapseLabelPredicate = NSPredicate(format: "label == %@", "收起简介")
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: collapseLabelPredicate, object: captionToggle)], timeout: 5),
            .completed
        )
        let expandedHeight = app.staticTexts["detailCaption"].frame.height
        XCTAssertGreaterThan(expandedHeight, collapsedHeight + 8)

        captionToggle.tap()
        let expandLabelPredicate = NSPredicate(format: "label == %@", "展开全部简介")
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: expandLabelPredicate, object: captionToggle)], timeout: 5),
            .completed
        )
        let recollapsedHeight = app.staticTexts["detailCaption"].frame.height
        XCTAssertLessThan(recollapsedHeight, expandedHeight - 8)
    }

    func testArtistProfileRedesignInfoSheetAndScrollSwipeLatency() {
        let app = launch()
        tap(app, "openFeatured")
        tap(app, "openArtistProfile")

        // 1. Verify Option A Apple Music-style hero + detached works bar
        XCTAssertTrue(app.staticTexts["artistProfileName"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["artistFollowButton"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["artistFollowingLink"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["artistWorkTab-illust"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["artistWorkTab-manga"].waitForExistence(timeout: 5))

        // 2. Open `i` info sheet and verify bio & close
        tap(app, "artistInfoButton")
        XCTAssertTrue(app.staticTexts["artistInfoBioText"].waitForExistence(timeout: 5))
        tap(app, "closeArtistInfoSheet")
        XCTAssertTrue(app.buttons["artistFollowButton"].waitForExistence(timeout: 5))

        // 3. Scroll down vertically first, then perform horizontal swipes illust <-> manga
        let scrollStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
        let scrollEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.34))
        scrollStart.press(forDuration: 0.04, thenDragTo: scrollEnd)

        let perfElement = app.descendants(matching: .any)["artistSwipePerfSummary"].firstMatch
        XCTAssertTrue(perfElement.waitForExistence(timeout: 5))

        var samples: [String] = []
        for round in 1...3 {
            // Swipe left on works area -> manga
            let rightPoint = app.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.65))
            let leftPoint = app.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.65))
            rightPoint.press(forDuration: 0.02, thenDragTo: leftPoint)

            let toMangaPredicate = NSPredicate(format: "value == %@", "manga")
            XCTAssertEqual(
                XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: toMangaPredicate, object: perfElement)], timeout: 5),
                .completed,
                "Round \(round): expected swipe left to switch to manga"
            )
            XCTAssertTrue(app.buttons["work-20101"].waitForExistence(timeout: 3))
            // Wait briefly for the 2-vsync CADisplayLink probe to record settledFrameMs
            let mangaSamplePredicate = NSPredicate(format: "label CONTAINS %@", "target=manga")
            XCTAssertEqual(
                XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: mangaSamplePredicate, object: perfElement)], timeout: 3),
                .completed
            )
            samples.append("round=\(round) L->manga: \(perfElement.label)")

            // Swipe right on works area -> illust
            leftPoint.press(forDuration: 0.02, thenDragTo: rightPoint)

            let toIllustPredicate = NSPredicate(format: "value == %@", "illust")
            XCTAssertEqual(
                XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: toIllustPredicate, object: perfElement)], timeout: 5),
                .completed,
                "Round \(round): expected swipe right to switch back to illust"
            )
            XCTAssertTrue(app.buttons["work-101"].waitForExistence(timeout: 3))
            let illustSamplePredicate = NSPredicate(format: "label CONTAINS %@", "target=illust")
            XCTAssertEqual(
                XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: illustSamplePredicate, object: perfElement)], timeout: 3),
                .completed
            )
            samples.append("round=\(round) R->illust: \(perfElement.label)")
        }

        let reportAttachment = XCTAttachment(string: samples.joined(separator: "\n"))
        reportAttachment.name = "ArtistSwipeLatencyMetrics"
        reportAttachment.lifetime = .keepAlways
        add(reportAttachment)
        print("ARTIST_SWIPE_METRICS_BEGIN\n\(samples.joined(separator: "\n"))\nARTIST_SWIPE_METRICS_END")
    }

    func testArtistProfileCommentsAndPrivateBookmarkTags() {
        let app = launch()
        tap(app, "openFeatured")

        // 1. Open Artist Profile and navigate to connections
        tap(app, "openArtistProfile")
        XCTAssertTrue(app.staticTexts["artistProfileName"].waitForExistence(timeout: 5))
        tap(app, "artistFollowButton")
        tap(app, "artistFollowingLink")
        XCTAssertTrue(app.segmentedControls["connectionsKindPicker"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()

        // 2. Scroll to reveal social actions, open comments and post a comment
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        start.press(forDuration: 0.05, thenDragTo: end)

        tap(app, "openCommentsButton")
        let commentField = app.textViews["commentInputField"].exists
            ? app.textViews["commentInputField"]
            : app.textFields["commentInputField"]
        XCTAssertTrue(commentField.waitForExistence(timeout: 5))
        commentField.tap()
        commentField.typeText("M2 UI 测试评论")
        tap(app, "submitCommentButton")
        XCTAssertTrue(app.staticTexts["M2 UI 测试评论"].waitForExistence(timeout: 5))
        tap(app, "closeCommentsSheet")

        // 3. Edit bookmark: switch to private + add custom tag, then verify in CollectionView
        tap(app, "editBookmarkButton")
        let visibilityPicker = app.segmentedControls["bookmarkVisibilityPicker"]
        XCTAssertTrue(visibilityPicker.waitForExistence(timeout: 5))
        visibilityPicker.buttons["非公开"].tap()

        let tagField = app.textFields["customBookmarkTagField"]
        XCTAssertTrue(tagField.waitForExistence(timeout: 5))
        tagField.tap()
        tagField.typeText("最爱")
        tap(app, "addCustomBookmarkTagButton")
        tap(app, "saveBookmarkButton")

        app.navigationBars.buttons.firstMatch.tap()
        tap(app, "收藏")
        tap(app, "collectionVisibilityTab-private")
        tap(app, "bookmarkTagFilter-最爱")
        XCTAssertTrue(app.buttons["work-101"].waitForExistence(timeout: 5))
    }

    func testCollectionEditorialTabsAndHorizontalSwipe() {
        let app = launch()

        // 1. 动态页：编辑感下划线标签 + 左右滑动切换（全部 -> 公开关注 -> 非公开关注 -> 全部）
        tap(app, "动态")
        let allTab = app.buttons["followingScopeTab-all"].firstMatch
        let publicTab = app.buttons["followingScopeTab-public"].firstMatch
        let privateTab = app.buttons["followingScopeTab-private"].firstMatch
        XCTAssertTrue(allTab.waitForExistence(timeout: 5))
        XCTAssertEqual(allTab.value as? String, "已选中")

        let swipeRightStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.84, dy: 0.55))
        let swipeLeftEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.55))

        // 左滑 -> 公开关注
        swipeRightStart.press(forDuration: 0.03, thenDragTo: swipeLeftEnd)
        let selectedPredicate = NSPredicate(format: "value == %@", "已选中")
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: selectedPredicate, object: publicTab)], timeout: 5),
            .completed
        )

        // 继续左滑 -> 非公开关注
        swipeRightStart.press(forDuration: 0.03, thenDragTo: swipeLeftEnd)
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: selectedPredicate, object: privateTab)], timeout: 5),
            .completed
        )

        // 点击「全部」标签直达回到首项
        allTab.tap()
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: selectedPredicate, object: allTab)], timeout: 5),
            .completed
        )

        // 2. 收藏页：编辑感下划线标签 + 左右滑动切换（公开收藏 <-> 非公开收藏）
        tap(app, "收藏")
        let pubBookmarkTab = app.buttons["collectionVisibilityTab-public"].firstMatch
        let privBookmarkTab = app.buttons["collectionVisibilityTab-private"].firstMatch
        XCTAssertTrue(pubBookmarkTab.waitForExistence(timeout: 5))
        XCTAssertEqual(pubBookmarkTab.value as? String, "已选中")

        swipeRightStart.press(forDuration: 0.03, thenDragTo: swipeLeftEnd)
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: selectedPredicate, object: privBookmarkTab)], timeout: 5),
            .completed
        )

        swipeLeftEnd.press(forDuration: 0.03, thenDragTo: swipeRightStart)
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: selectedPredicate, object: pubBookmarkTab)], timeout: 5),
            .completed
        )
    }

    func testDiscoverDoubleTapScrollToTopAndRefresh() {
        let app = launch()
        let heroTitle = app.staticTexts["featuredArtworkTitle"].firstMatch
        XCTAssertTrue(heroTitle.waitForExistence(timeout: 5))
        XCTAssertEqual(heroTitle.label, "夏の彼方")
        let heroBefore = app.buttons["openFeatured"].firstMatch
        XCTAssertTrue(heroBefore.waitForExistence(timeout: 5))
        let initialHeroY = heroBefore.frame.minY

        // 先大幅向下滚动，确保不在顶部
        app.swipeUp()
        app.swipeUp()
        let scrolledCard = app.buttons["work-106"].firstMatch
        XCTAssertTrue(scrolledCard.waitForExistence(timeout: 5))

        // 双击底部「发现」Tab：应平滑回到顶部并刷新发现页（离线示例切换到「夕暮れの街」）
        let discoverTab = app.tabBars.buttons["发现"].firstMatch
        XCTAssertTrue(discoverTab.waitForExistence(timeout: 5))
        discoverTab.doubleTap()

        let refreshedPredicate = NSPredicate(format: "label == %@", "夕暮れの街")
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: refreshedPredicate, object: heroTitle)], timeout: 5),
            .completed
        )

        let heroAfter = app.buttons["openFeatured"].firstMatch
        XCTAssertTrue(heroAfter.waitForExistence(timeout: 5))
        let returnedToTop = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in
                abs(heroAfter.frame.minY - initialHeroY) <= 48
            },
            object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [returnedToTop], timeout: 5), .completed)
    }

    func testArtworkDetailHorizontalPagingAndPullToViewer() {
        let app = launch()
        tap(app, "openFeatured")

        let detailIndicator = app.staticTexts["detailPageIndicator"]
        XCTAssertTrue(detailIndicator.waitForExistence(timeout: 5))
        XCTAssertEqual(detailIndicator.label, "1 / 3")

        // 1. 在详情页大图上直接左右滑动翻页（1/3 -> 2/3 -> 3/3 -> 2/3）
        let heroRight = app.coordinate(withNormalizedOffset: CGVector(dx: 0.84, dy: 0.32))
        let heroLeft = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.32))

        heroRight.press(forDuration: 0.03, thenDragTo: heroLeft)
        let page2Predicate = NSPredicate(format: "label == %@", "2 / 3")
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: page2Predicate, object: detailIndicator)], timeout: 5),
            .completed
        )

        heroRight.press(forDuration: 0.03, thenDragTo: heroLeft)
        let page3Predicate = NSPredicate(format: "label == %@", "3 / 3")
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: page3Predicate, object: detailIndicator)], timeout: 5),
            .completed
        )

        heroLeft.press(forDuration: 0.03, thenDragTo: heroRight)
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: page2Predicate, object: detailIndicator)], timeout: 5),
            .completed
        )

        // 2. 在详情页顶部持续下拉，打开当前页（第 2 页）全屏大图
        let pullStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.28))
        let pullEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.86))
        pullStart.press(forDuration: 0.05, thenDragTo: pullEnd)

        let viewerIndicator = app.staticTexts["viewerPageIndicator"]
        XCTAssertTrue(viewerIndicator.waitForExistence(timeout: 5))
        XCTAssertEqual(viewerIndicator.label, "2 / 3")

        // 3. 在全屏大图里直接左右滑动翻到第 3 页，关闭后详情页保持同步
        let viewerRight = app.coordinate(withNormalizedOffset: CGVector(dx: 0.84, dy: 0.5))
        let viewerLeft = app.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.5))
        viewerRight.press(forDuration: 0.03, thenDragTo: viewerLeft)
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: page3Predicate, object: viewerIndicator)], timeout: 5),
            .completed
        )

        tap(app, "viewerCloseButton")
        XCTAssertTrue(detailIndicator.waitForExistence(timeout: 5))
        XCTAssertEqual(detailIndicator.label, "3 / 3")
    }

    func testSearchEnhancementsAndRankingHistory() {
        let app = launch()

        // 1. Ranking: new mode (男性向) + historical date picker + clear badge
        tap(app, "排行")
        tap(app, "男性向")
        XCTAssertTrue(app.buttons["winner-101"].waitForExistence(timeout: 5))
        tap(app, "rankingDateButton")
        tap(app, "confirmRankingDateButton")
        let dateBadge = app.buttons["rankingActiveDateBadge"]
        XCTAssertTrue(dateBadge.waitForExistence(timeout: 5))
        dateBadge.tap()

        // 2. Search: popular preview + filter sheet + user search + direct ID jump
        tap(app, "搜索")
        tap(app, "tag-星空")
        XCTAssertTrue(app.buttons["openSearchFilterButton"].waitForExistence(timeout: 5))
        tap(app, "openSearchFilterButton")
        let aiPicker = app.segmentedControls["searchAIFilterPicker"]
        XCTAssertTrue(aiPicker.waitForExistence(timeout: 5))
        aiPicker.buttons["排除 AI 作品"].tap()
        tap(app, "applySearchFiltersButton")

        let modePicker = app.segmentedControls["searchModePicker"]
        XCTAssertTrue(modePicker.waitForExistence(timeout: 5))
        modePicker.buttons["画师"].tap()

        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 5))
        searchField.tap()
        if searchField.buttons["Clear text"].exists {
            searchField.buttons["Clear text"].tap()
        } else if searchField.buttons["清除文本"].exists {
            searchField.buttons["清除文本"].tap()
        } else {
            let clearBtn = searchField.buttons.firstMatch
            if clearBtn.exists { clearBtn.tap() }
        }
        searchField.typeText("101")
        tap(app, "directJumpArtwork-101")
        XCTAssertTrue(app.buttons["follow"].waitForExistence(timeout: 5))
    }

    func testSpotlightAndRecommendedArtists() {
        let app = launch()

        // 1. Recommended artists page from Discover
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        start.press(forDuration: 0.05, thenDragTo: end)

        tap(app, "openRecommendedArtists")
        XCTAssertTrue(app.navigationBars["推荐画师"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()

        // 2. Discover tag recommendation filter
        tap(app, "discoverTag-星空")
        XCTAssertTrue(app.buttons["discoverTagMoreButton"].waitForExistence(timeout: 5))
        tap(app, "discoverTag-all")

        // 3. Pixivision Spotlight tab -> open article -> jump to artwork detail
        tap(app, "特辑")
        tap(app, "spotlightArticle-9101")
        XCTAssertTrue(app.staticTexts["spotlightArticleTitle"].waitForExistence(timeout: 5))
        tap(app, "spotlightWork-101")
        XCTAssertTrue(app.buttons["follow"].waitForExistence(timeout: 5))
    }

    func testMangaSeriesWatchlistAndNovelReader() {
        let app = launch()

        // 1. Open manga series from featured artwork detail & toggle watchlist
        tap(app, "openFeatured")
        tap(app, "openMangaSeriesButton")
        XCTAssertTrue(app.staticTexts["mangaSeriesTitle"].waitForExistence(timeout: 5))
        tap(app, "mangaWatchlistToggleButton")
        tap(app, "mangaWatchlistToggleButton")
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()

        // 2. Open Manga Watchlist from Discover -> 漫画
        tap(app, "漫画")
        tap(app, "openMangaWatchlistButton")
        XCTAssertTrue(app.buttons["watchlistSeries-7001"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()

        // 3. Switch to 小说 -> open chaptered novel reader -> flip page & switch theme & open series TOC
        tap(app, "小说")
        tap(app, "novel-8101")
        XCTAssertTrue(app.staticTexts["novelReaderTitle"].waitForExistence(timeout: 5))
        tap(app, "novelTypographyButton")
        let themePicker = app.segmentedControls["novelThemePicker"]
        XCTAssertTrue(themePicker.waitForExistence(timeout: 5))
        themePicker.buttons["暖纸"].tap()
        tap(app, "closeTypographySheet")

        tap(app, "novelSeriesTOCButton")
        tap(app, "novelChapter-8102")
        XCTAssertTrue(app.staticTexts["novelReaderTitle"].waitForExistence(timeout: 5))
    }

    func testSettingsHistoryAndContentFilter() {
        let app = launch()

        // 1. Visit featured artwork so browsing history records it
        tap(app, "openFeatured")
        XCTAssertTrue(app.buttons["follow"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()

        // 2. Open Settings Center
        tap(app, "openSettings")
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5))

        // 3. Check Browsing History has artwork 101
        tap(app, "settingsHistoryLink")
        XCTAssertTrue(app.buttons["historyEntry-101"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()

        // 4. Check Download Center opens cleanly
        tap(app, "settingsDownloadsLink")
        XCTAssertTrue(app.navigationBars["下载任务"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()

        // 5. Switch accent color & open Content Filter -> add blocked tag
        tap(app, "accentColor-雫蓝")
        tap(app, "settingsContentFilterLink")
        let blockField = app.textFields["blockTagField"]
        XCTAssertTrue(blockField.waitForExistence(timeout: 5))
        blockField.tap()
        blockField.typeText("测试屏蔽")
        tap(app, "addBlockTagButton")
        XCTAssertTrue(app.staticTexts["#测试屏蔽"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()

        // 6. Close Settings
        tap(app, "closeSettingsSheet")
        XCTAssertTrue(app.buttons["openFeatured"].waitForExistence(timeout: 5))
    }

    func testDiscoverFeaturedSwitchingAndRefresh() {
        let app = launch()
        XCTAssertTrue(app.staticTexts["夏の彼方"].waitForExistence(timeout: 5))

        tap(app, "featuredThumb-1")
        XCTAssertTrue(app.staticTexts["夕暮れの街"].waitForExistence(timeout: 5))

        tap(app, "featuredThumb-2")
        XCTAssertTrue(app.staticTexts["Blue hour"].waitForExistence(timeout: 5))

        tap(app, "featuredThumb-0")
        XCTAssertTrue(app.staticTexts["夏の彼方"].waitForExistence(timeout: 5))

        tap(app, "discoverRefreshButton")
        XCTAssertTrue(app.staticTexts["夕暮れの街"].waitForExistence(timeout: 5))
    }

    func testDiscoverDefaultsToTwoColumnWaterfall() {
        let app = launch()
        app.swipeUp()

        let first = app.buttons["work-102"]
        let second = app.buttons["work-103"]
        let third = app.buttons["work-104"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        XCTAssertTrue(third.waitForExistence(timeout: 5))

        let left = first.frame
        let right = second.frame
        let next = third.frame
        XCTAssertEqual(left.minY, right.minY, accuracy: 1)
        XCTAssertEqual(left.width, right.width, accuracy: 1)
        XCTAssertLessThan(left.maxX, right.minX)
        // 102 is portrait (3:4), 103 is landscape (3:2). Full-bleed card images yield width * 2/3 delta.
        XCTAssertEqual(left.height - right.height, left.width * 2 / 3, accuracy: 3)
        XCTAssertEqual(right.minX, next.minX, accuracy: 1)
        XCTAssertEqual(next.minY - right.maxY, 12, accuracy: 1.5)
        XCTAssertLessThan(next.minY, left.maxY)
    }

    func testWaterfallColumnSwitchPersistenceAndDetailReturn() {
        var app = launch()
        let scrollStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
        let scrollEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30))
        scrollStart.press(forDuration: 0.05, thenDragTo: scrollEnd)

        // 1. 默认两列，切换为三列后应同行展示 3 张无重叠卡片，且标题不大幅跳动
        let toggle = app.buttons["gridColumnToggleButton"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        let toggleYBefore = toggle.frame.minY
        toggle.tap()

        let c1 = app.buttons["work-102"].firstMatch
        let c2 = app.buttons["work-103"].firstMatch
        let c3 = app.buttons["work-104"].firstMatch
        XCTAssertTrue(c1.waitForExistence(timeout: 5))
        XCTAssertTrue(c2.waitForExistence(timeout: 5))
        XCTAssertTrue(c3.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.frame.minY, toggleYBefore, accuracy: 24)
        XCTAssertEqual(c1.frame.minY, c2.frame.minY, accuracy: 2)
        XCTAssertEqual(c2.frame.minY, c3.frame.minY, accuracy: 2)
        XCTAssertLessThan(c1.frame.maxX, c2.frame.minX)
        XCTAssertLessThan(c2.frame.maxX, c3.frame.minX)

        // 2. 重启保留用户的三列偏好
        app.terminate()
        app = launch(reset: false)
        app.swipeUp()
        let persisted1 = app.buttons["work-102"].firstMatch
        let persisted2 = app.buttons["work-103"].firstMatch
        let persisted3 = app.buttons["work-104"].firstMatch
        XCTAssertTrue(persisted1.waitForExistence(timeout: 5))
        XCTAssertTrue(persisted2.waitForExistence(timeout: 5))
        XCTAssertTrue(persisted3.waitForExistence(timeout: 5))
        XCTAssertEqual(persisted1.frame.minY, persisted3.frame.minY, accuracy: 2)

        // 3. 切回两列，进入作品详情再返回，仍停留在可接续浏览的位置
        let toggleAgain = app.buttons["gridColumnToggleButton"].firstMatch
        XCTAssertTrue(toggleAgain.waitForExistence(timeout: 5))
        toggleAgain.tap()

        let cardBefore = app.buttons["work-106"].firstMatch
        for _ in 0..<2 where !cardBefore.exists || !cardBefore.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(cardBefore.waitForExistence(timeout: 5))
        let yBefore = cardBefore.frame.minY
        cardBefore.tap()
        XCTAssertTrue(app.buttons["follow"].waitForExistence(timeout: 5))

        app.navigationBars.buttons.firstMatch.tap()
        let cardAfter = app.buttons["work-106"].firstMatch
        XCTAssertTrue(cardAfter.waitForExistence(timeout: 5))
        XCTAssertEqual(cardAfter.frame.minY, yBefore, accuracy: 36)
    }

    func testLongPressImageContextMenu() {
        let app = launch()

        // 1. Long-press a grid artwork card on Discover
        let scrollStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
        let scrollEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        scrollStart.press(forDuration: 0.05, thenDragTo: scrollEnd)

        let gridCard = app.buttons["work-102"].firstMatch
        XCTAssertTrue(gridCard.waitForExistence(timeout: 5))
        gridCard.press(forDuration: 1.0)

        let saveCardAction = app.buttons["保存原图到相册"].firstMatch
        XCTAssertTrue(saveCardAction.waitForExistence(timeout: 5))
        let copyCardID = app.buttons["复制作品 ID"].firstMatch
        XCTAssertTrue(copyCardID.waitForExistence(timeout: 3))
        copyCardID.tap()

        // Scroll back to top and open featured multi-page artwork (work 101, 3 pages)
        scrollEnd.press(forDuration: 0.05, thenDragTo: scrollStart)
        tap(app, "openFeatured")

        // 2. Long-press hero image in ArtworkDetail
        let heroImage = app.buttons["detailHeroImage"].firstMatch
        XCTAssertTrue(heroImage.waitForExistence(timeout: 5))
        heroImage.press(forDuration: 1.0)

        XCTAssertTrue(app.buttons["保存第 1 页原图"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["保存全部 3 张原图"].waitForExistence(timeout: 3))

        // Open fullscreen directly from the context menu
        let openFullscreen = app.buttons["全屏查看"].firstMatch
        XCTAssertTrue(openFullscreen.waitForExistence(timeout: 3))
        openFullscreen.tap()

        // 3. Long-press fullscreen artwork image in ArtworkViewerView
        let viewerIndicator = app.staticTexts["viewerPageIndicator"]
        XCTAssertTrue(viewerIndicator.waitForExistence(timeout: 5))
        XCTAssertEqual(viewerIndicator.label, "1 / 3")

        let viewerCenter = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        viewerCenter.press(forDuration: 1.0)

        XCTAssertTrue(app.buttons["保存第 1 页原图"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["保存全部 3 张原图"].waitForExistence(timeout: 3))

        let copyViewerID = app.buttons["复制作品 ID"].firstMatch
        XCTAssertTrue(copyViewerID.waitForExistence(timeout: 3))
        copyViewerID.tap()

        tap(app, "viewerCloseButton")
        XCTAssertTrue(app.buttons["follow"].waitForExistence(timeout: 5))
    }

    func testSearchDeduplicationAndPopularPreviewToggle() {
        let app = launch()

        // 1. 星空：热门预览展示 103，正文展示 106，按作品 ID 无重复
        tap(app, "搜索")
        tap(app, "tag-星空")
        let previewSection = app.otherElements["popularPreviewSection"]
        XCTAssertTrue(previewSection.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["work-103"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["work-106"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "work-103").count, 1)
        XCTAssertEqual(app.buttons.matching(identifier: "work-106").count, 1)

        // 2. 关闭热门预览：预览区隐藏，103 与 106 均在正文展示且无重复
        tap(app, "openSearchFilterButton")
        togglePopularPreview(in: app, expectedValue: "0")
        tap(app, "applySearchFiltersButton")

        let hiddenPredicate = NSPredicate(format: "exists == false")
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: hiddenPredicate, object: previewSection)], timeout: 5),
            .completed
        )
        XCTAssertTrue(app.buttons["work-103"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["work-106"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "work-103").count, 1)
        XCTAssertEqual(app.buttons.matching(identifier: "work-106").count, 1)

        // 3. 重新开启热门预览，搜索无有效预览的标签（樱花）：预览区自动隐藏
        tap(app, "openSearchFilterButton")
        togglePopularPreview(in: app, expectedValue: "1")
        tap(app, "applySearchFiltersButton")

        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 5))
        searchField.tap()
        clearSearchField(searchField)
        searchField.typeText("樱花")
        XCTAssertTrue(app.buttons["work-104"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["work-111"].waitForExistence(timeout: 5))
        XCTAssertFalse(previewSection.exists)

        // 4. 搜索完全重叠词（夏の彼方 -> 仅命中 101）：展示预览与提示，不误报无结果
        searchField.tap()
        clearSearchField(searchField)
        searchField.typeText("夏の彼方")
        XCTAssertTrue(previewSection.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "work-101").count, 1)
        XCTAssertTrue(app.staticTexts["searchAllInPreviewNotice"].waitForExistence(timeout: 5))
    }

    private func togglePopularPreview(in app: XCUIApplication, expectedValue: String) {
        let toggle = app.switches["searchPopularPreviewToggle"].firstMatch
        for _ in 0..<4 where !toggle.exists || !toggle.isHittable {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "Missing: searchPopularPreviewToggle")
        let innerSwitch = toggle.switches.firstMatch
        if innerSwitch.exists {
            innerSwitch.tap()
        } else {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        }
        let valuePredicate = NSPredicate(format: "value == %@", expectedValue)
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: valuePredicate, object: toggle)], timeout: 5),
            .completed,
            "Expected searchPopularPreviewToggle value to become \(expectedValue)"
        )
    }

    private func clearSearchField(_ searchField: XCUIElement) {
        if searchField.buttons["Clear text"].exists {
            searchField.buttons["Clear text"].tap()
        } else if searchField.buttons["清除文本"].exists {
            searchField.buttons["清除文本"].tap()
        } else {
            let clearBtn = searchField.buttons.firstMatch
            if clearBtn.exists { clearBtn.tap() }
        }
    }

    private func tap(_ app: XCUIApplication, _ identifier: String) {
        let element = app.buttons[identifier].firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 5), "Missing: \(identifier)")
        element.tap()
    }
}
