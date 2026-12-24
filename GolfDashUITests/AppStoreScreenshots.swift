import XCTest

/// Captures the screens for the App Store listing, on sample data. Not a
/// check: it's skipped unless the "App Store screenshots" workflow asks for
/// it. `scripts/app-store/compose.py` adds the captions, by the names used
/// here. See docs/app-store/submission.md.
final class AppStoreScreenshots: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["APP_STORE_SCREENSHOTS"] == "1",
                          "Only for the App Store screenshots workflow")
        // One screen that can't be reached shouldn't cost the others.
        continueAfterFailure = true
    }

    func testCapture() throws {
        // Fill the phone with sample data.
        launch(["-demoMode", "NO", "-dataSource", "trackMan", "-resetFeedAge", "YES"])
        let sample = app.buttons["Try with sample data"]
        XCTAssertTrue(sample.waitForExistence(timeout: 60), "The welcome screen never appeared")
        sample.tap()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 60), "Sample data never loaded")
        settle(8)

        // The same data as someone who imported it sees it: the listing leads
        // with your own files.
        launch(["-demoMode", "NO", "-dataSource", "files"])
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 60), "The dashboards never appeared")
        settle(5)
        snapshot("home")

        open("Progress")
        snapshot("progress")

        open("Rounds")
        let round = app.buttons.matching(NSPredicate(format: "label CONTAINS ' holes'")).firstMatch
        if tap(round, "a round") {
            settle(3)
            snapshot("round")
            app.swipeUp()
            settle()
            snapshot("scorecard")
            let hole = app.buttons["hole-4"]
            for _ in 0..<10 where !(hole.exists && hole.isHittable) { app.swipeUp() }
            if tap(hole, "hole 4") {
                snapshot("hole")
                drag(from: 0.75, to: 0.40)
                snapshot("hole-map")
            }
        }

        open("Practice")
        snapshot("practice")
        if tap(app.buttons.matching(NSPredicate(format: "label CONTAINS 'My yardages'")).firstMatch, "yardages") {
            settle(3)
            snapshot("clubs")
            back()
        }
        if tap(app.buttons.matching(NSPredicate(format: "label CONTAINS ' shots'")).firstMatch, "a session") {
            settle(3)
            snapshot("strikes")
        }

        // The import screen, from a fresh start.
        launch(["-demoMode", "NO", "-dataSource", "trackMan", "-importExamples", "YES"])
        if tap(app.buttons["Use my own files"], "own files") {
            settle(2)
            snapshot("import")
        }

        // The Feed's leaderboard, on made-up friends.
        launch(["-demoMode", "YES", "-sampleFeed", "YES", "-sampleFeedListing", "YES", "-resetFeedAge", "YES",
                "-leaderboardMetric", "gross"])
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 60), "Sample data didn't open")
        settle(3)
        open("Feed")
        let month = app.textFields["Month (1 to 12)"]
        if tap(month, "the birth month") {
            month.typeText("6")
            let year = app.textFields["Year (4 digits)"]
            year.tap()
            year.typeText("1985")
            app.buttons["Continue"].firstMatch.tap()
            settle(3)
        }
        snapshot("feed")
        if tap(app.buttons["Leaderboard"].firstMatch, "the leaderboard") {
            settle(2)
            snapshot("leaderboard")
        }
    }

    // MARK: - Helpers

    private func launch(_ arguments: [String]) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
    }

    private func open(_ tab: String) {
        app.tabBars.firstMatch.buttons[tab].tap()
        settle(2.5)
    }

    private func tap(_ element: XCUIElement, _ name: String) -> Bool {
        guard element.waitForExistence(timeout: 20) else {
            XCTFail("Couldn't find \(name)")
            return false
        }
        element.tap()
        settle()
        return true
    }

    private func back() {
        app.navigationBars.buttons.element(boundBy: 0).tap()
        settle()
    }

    /// Scrolls slowly, so the page stops where the finger does.
    private func drag(from start: CGFloat, to end: CGFloat) {
        let screen = app.windows.firstMatch
        screen.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: start))
            .press(forDuration: 0.1, thenDragTo: screen.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: end)),
                   withVelocity: .slow, thenHoldForDuration: 0.5)
        settle()
    }

    private func settle(_ seconds: TimeInterval = 1.5) {
        Thread.sleep(forTimeInterval: seconds)
    }

    private func snapshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
