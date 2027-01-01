import XCTest

/// Captures the screens for the App Store listing, on sample data. Not a
/// check: it's skipped unless the "App Store screenshots" workflow asks for
/// it. `scripts/app-store/compose.py` adds the captions, by the names used
/// here. See docs/testing.md.
///
/// Each part of the listing is its own test, so one that gets stuck can be
/// retried alone and doesn't cost the others.
final class AppStoreScreenshots: XCTestCase {
    private var app: XCUIApplication!
    /// A folder on the Mac: simulator tests can write there directly, so the
    /// pictures survive a run that's cut short.
    private var folder: URL!

    override func setUpWithError() throws {
        guard let path = ProcessInfo.processInfo.environment["APP_STORE_SCREENSHOTS"], !path.isEmpty else {
            throw XCTSkip("Only for the App Store screenshots workflow")
        }
        folder = URL(fileURLWithPath: path, isDirectory: true)
        continueAfterFailure = false
    }

    func testHomeAndProgress() throws {
        try openDashboards()
        try snapshot("home")
        // Strokes gained can't come from imported files, so this one mustn't
        // say "Your files" at the top.
        launch(["-demoMode", "YES", "-hideSampleBanner", "YES"])
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 60), "Sample data didn't open")
        settle(5)
        open("Progress")
        try snapshot("progress")
    }

    func testRound() throws {
        try openDashboards()
        openRound()
        try snapshot("round")
        openHole4()
        drag(from: 0.75, to: 0.40)
        try snapshot("hole-map")
    }

    /// The approach: the whole pattern fits, with the green and its bunkers.
    func testShotPattern() throws {
        try openDashboards()
        openRound()
        openHole4()
        tap(app.buttons["Shot pattern"].firstMatch, "the shot pattern")
        tap(app.buttons["Approach"].firstMatch, "the approach")
        let share = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'percent finish on the green'")).firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 20), "The approach pattern never appeared")
        drag(from: 0.75, to: 0.40)
        try snapshot("shot-pattern")
    }

    func testClubs() throws {
        try openDashboards()
        open("Practice")
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS 'My yardages'")).firstMatch, "yardages")
        settle(3)
        try snapshot("clubs")
    }

    func testStrikes() throws {
        try openDashboards()
        open("Practice")
        // A session's row says "50 shots"; the routine card says "every shot".
        tap(app.buttons.matching(NSPredicate(format: "label MATCHES '.*[0-9]+ shots.*'")).firstMatch, "a session")
        settle(3)
        try snapshot("strikes")
    }

    func testImport() throws {
        launch(["-demoMode", "NO", "-dataSource", "trackMan"])
        tap(app.buttons["I have files"], "own files")
        settle(2)
        try snapshot("import")
    }

    /// On made-up friends, because CI can't sign in.
    func testLeaderboard() throws {
        launch(["-demoMode", "YES", "-sampleFeed", "YES", "-sampleFeedListing", "YES", "-resetFeedAge", "YES",
                "-leaderboardMetric", "gross"])
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 60), "Sample data didn't open")
        settle(8)
        open("Feed")
        let month = app.textFields["Month (1 to 12)"]
        tap(month, "the birth month")
        month.typeText("6")
        let year = app.textFields["Year (4 digits)"]
        year.tap()
        year.typeText("1985")
        app.buttons["Continue"].firstMatch.tap()
        settle(3)
        tap(app.buttons["Leaderboard"].firstMatch, "the leaderboard")
        settle(2)
        try snapshot("leaderboard")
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

    private func openRound() {
        open("Rounds")
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS ' holes'")).firstMatch, "a round")
        settle(3)
    }

    private func openHole4() {
        let hole = app.buttons["hole-4"]
        for _ in 0..<12 where !(hole.exists && hole.isHittable) { app.swipeUp() }
        tap(hole, "hole 4")
    }

    /// Fills the phone with sample data, then shows it the way someone who
    /// imported it sees it, since the listing leads with your own files.
    private func openDashboards() throws {
        launch(["-demoMode", "YES"])
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 60), "Sample data never loaded")
        settle(8)
        launch(["-demoMode", "NO", "-dataSource", "files"])
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 60), "The dashboards never appeared")
        settle(5)
    }

    private func tap(_ element: XCUIElement, _ name: String) {
        XCTAssertTrue(element.waitForExistence(timeout: 20), "Couldn't find \(name)")
        element.tap()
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

    private func snapshot(_ name: String) throws {
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appendingPathComponent("\(name).png"))
    }
}
