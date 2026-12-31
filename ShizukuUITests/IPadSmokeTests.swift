import XCTest

@MainActor
final class IPadSmokeTests: XCTestCase {
    private func launchPad() throws -> XCUIApplication {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad-only layout verification")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetFixtures", "-AppleLanguages", "(zh-Hans)"]
        app.launch()
        return app
    }

    private func tapBack(_ app: XCUIApplication) {
        let back = app.navigationBars.buttons["BackButton"].firstMatch
        if back.waitForExistence(timeout: 3) {
            back.tap()
        } else {
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
    }

    func testPadLandscapeDiscoverDetailRankingSettingsAndNovel() throws {
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = try launchPad()

        // 1. Discover wide hero + multi-column waterfall (>= 3 cards side-by-side)
        XCTAssertTrue(app.buttons["openFeatured"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["regularGridColumnsMenu"].waitForExistence(timeout: 5))

        let card102 = app.buttons["work-102"].firstMatch
        let card103 = app.buttons["work-103"].firstMatch
        let card104 = app.buttons["work-104"].firstMatch
        XCTAssertTrue(card102.waitForExistence(timeout: 5))
        XCTAssertTrue(card103.waitForExistence(timeout: 5))
        XCTAssertTrue(card104.waitForExistence(timeout: 5))
        XCTAssertEqual(card102.frame.minY, card103.frame.minY, accuracy: 2)
        XCTAssertEqual(card103.frame.minY, card104.frame.minY, accuracy: 2)
        XCTAssertLessThan(card102.frame.maxX, card103.frame.minX)
        XCTAssertLessThan(card103.frame.maxX, card104.frame.minX)

        // Toggle native iPadOS 26 Sidebar open and closed
        let toggleSidebar = app.buttons["ToggleSidebar"].firstMatch
        if toggleSidebar.waitForExistence(timeout: 3) {
            toggleSidebar.tap()
            Thread.sleep(forTimeInterval: 0.4)
            toggleSidebar.tap()
            Thread.sleep(forTimeInterval: 0.4)
        }

        // 2. Open Featured Artwork Detail -> verify split stage & inline comments inspector
        app.buttons["openFeatured"].firstMatch.tap()
        let inspectorPicker = app.segmentedControls["detailInspectorTabPicker"]
        XCTAssertTrue(inspectorPicker.waitForExistence(timeout: 6))
        let heroImg = app.buttons["detailHeroImage"].firstMatch
        XCTAssertTrue(heroImg.waitForExistence(timeout: 5))
        XCTAssertLessThan(heroImg.frame.maxX, inspectorPicker.frame.minX + 8)

        // Switch multi-page thumbnail on stage filmstrip
        let page2Thumb = app.buttons["detailPageThumb-1"].firstMatch
        XCTAssertTrue(page2Thumb.waitForExistence(timeout: 5))
        page2Thumb.tap()
        let indicator = app.staticTexts["detailPageIndicator"]
        XCTAssertTrue(indicator.waitForExistence(timeout: 5))
        XCTAssertEqual(indicator.label, "2 / 3")

        // Switch inspector to inline comments without modal sheet
        inspectorPicker.buttons.element(boundBy: 1).tap()
        let commentField = app.textViews["commentInputField"].exists
            ? app.textViews["commentInputField"]
            : app.textFields["commentInputField"]
        XCTAssertTrue(commentField.waitForExistence(timeout: 5))

        // Open Artist Profile from inspector
        app.buttons["openArtistProfile"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["artistProfileName"].waitForExistence(timeout: 5))
        tapBack(app)
        tapBack(app)

        // 3. Open native Split Settings sheet
        let openSettings = app.buttons["openSettings"].firstMatch
        XCTAssertTrue(openSettings.waitForExistence(timeout: 5))
        openSettings.tap()
        XCTAssertTrue(app.buttons["closeSettingsSheet"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["accentColor-雫蓝"].waitForExistence(timeout: 5))
        app.buttons["closeSettingsSheet"].firstMatch.tap()

        // 4. Open Novel Reader in landscape -> verify typography popover with iPad column picker
        app.buttons["小说"].firstMatch.tap()
        let novelCard = app.buttons["novel-8101"].firstMatch
        XCTAssertTrue(novelCard.waitForExistence(timeout: 5))
        novelCard.tap()
        XCTAssertTrue(app.staticTexts["novelReaderTitle"].waitForExistence(timeout: 5))
        app.buttons["novelTypographyButton"].firstMatch.tap()
        XCTAssertTrue(app.segmentedControls["novelColumnModePicker"].waitForExistence(timeout: 5))
        app.buttons["closeTypographySheet"].firstMatch.tap()
        tapBack(app)

        // 5. Ranking Top-3 podium + Calendar Popover
        app.buttons["排行"].firstMatch.tap()
        XCTAssertTrue(app.buttons["winner-110"].waitForExistence(timeout: 5))
        app.buttons["rankingDateButton"].firstMatch.tap()
        XCTAssertTrue(app.buttons["confirmRankingDateButton"].waitForExistence(timeout: 5))
        app.buttons["confirmRankingDateButton"].firstMatch.tap()
        XCTAssertTrue(app.buttons["rankingActiveDateBadge"].waitForExistence(timeout: 5))
    }
}
