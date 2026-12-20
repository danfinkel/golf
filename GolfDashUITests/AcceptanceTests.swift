import XCTest

/// Off-device acceptance tests: a fresh install walked through the main
/// screens on sample data, the way a tester would on TestFlight.
///
/// Each step saves a screenshot. CI posts them on the pull request, so a
/// change can be looked at before it reaches TestFlight. A crash, a missing
/// tab or a screen that never appears fails the test.
///
/// Run locally: Xcode > Product > Test (⌘U) on an iPhone simulator.
final class AcceptanceTests: XCTestCase {
    private var app: XCUIApplication!
    private var shot = 0

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        // Start from a clean install every time: no saved demo mode, no data.
        app.launchArguments += ["-demoMode", "NO"]
        app.launch()
    }

    func testSampleDataTour() throws {
        // Welcome screen, after the one-second splash.
        let sample = app.buttons["Try with sample data"]
        XCTAssertTrue(sample.waitForExistence(timeout: 20), "The welcome screen never appeared")
        snapshot("Welcome")

        sample.tap()

        let tabs = ["Home", "Practice", "Rounds", "Progress", "Feed"]
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 20), "The tab bar never appeared after choosing sample data")
        // Sample data loads on the first sync; give it a moment.
        settle(3)

        for tab in tabs {
            let button = tabBar.buttons[tab]
            XCTAssertTrue(button.waitForExistence(timeout: 10), "No \(tab) tab")
            button.tap()
            settle()
            assertRunning(after: "opening \(tab)")
            snapshot(tab)
        }

        // A round's page: the first round in the list (its row says "18 holes").
        tabBar.buttons["Rounds"].tap()
        settle()
        let holes = NSPredicate(format: "label CONTAINS ' holes'")
        var round = app.buttons.matching(holes).firstMatch
        if !round.waitForExistence(timeout: 5) {
            round = app.cells.containing(.staticText, identifier: nil).matching(holes).firstMatch
        }
        XCTAssertTrue(round.waitForExistence(timeout: 10), "Rounds has no rounds on sample data")
        round.tap()
        settle(2)
        assertRunning(after: "opening a round")
        XCTAssertTrue(app.navigationBars.buttons["Rounds"].waitForExistence(timeout: 10),
                      "Tapping a round didn't open its page")
        // The course summary sits above the round summary, written from the
        // sample course's scorecard.
        XCTAssertTrue(app.staticTexts["courseSummary"].waitForExistence(timeout: 5),
                      "The round page has no course summary")
        snapshot("Round")
        app.swipeUp()
        settle()
        snapshot("Round, scrolled")

        // A hole's map: hole 4 of the sample course has water down the left,
        // drawn under the shot traces from its (made-up) mapped shapes.
        let hole = app.buttons["hole-4"]
        for _ in 0..<10 where !(hole.exists && hole.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(hole.waitForExistence(timeout: 5), "The round page has no hole list")
        hole.tap()
        settle()
        assertRunning(after: "opening a hole")
        XCTAssertTrue(app.navigationBars["Hole 4"].waitForExistence(timeout: 10), "Tapping a hole didn't open it")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'shapes are made up'")).firstMatch
                        .waitForExistence(timeout: 5), "The hole map isn't drawn over the course's shapes")
        snapshot("Hole map")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        settle()
        app.navigationBars.buttons["Rounds"].tap()
        settle()

        // Settings, from the button at the top right of every tab.
        tabBar.buttons["Home"].tap()
        settle()
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10), "No Settings button on Home")
        settings.tap()
        settle()
        assertRunning(after: "opening Settings")
        snapshot("Settings")
    }

    // MARK: - Helpers

    /// Lets animations and async loads finish before a screenshot.
    private func settle(_ seconds: TimeInterval = 1.5) {
        _ = app.wait(for: .runningForeground, timeout: 5)
        Thread.sleep(forTimeInterval: seconds)
    }

    private func assertRunning(after step: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(app.state, .runningForeground, "The app stopped running after \(step)", file: file, line: line)
    }

    /// Saves a full-screen screenshot that CI posts on the pull request.
    private func snapshot(_ name: String) {
        shot += 1
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = String(format: "%02d %@", shot, name)
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
