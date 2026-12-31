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

    private func tap(_ app: XCUIApplication, _ identifier: String) {
        let element = app.buttons[identifier].firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 5), "Missing: \(identifier)")
        element.tap()
    }
}
