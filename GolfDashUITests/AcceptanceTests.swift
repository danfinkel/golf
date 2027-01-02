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
        app.launchArguments += ["-demoMode", "NO", "-dataSource", "trackMan"]
        // The system file picker can't be driven here, so "Choose files"
        // takes the app's own example files.
        app.launchArguments += ["-importExamples", "YES"]
        app.launchArguments += ["-resetFeedAge", "YES"]
        app.launch()
    }

    /// First launch without TrackMan: import CSV files and use the app on
    /// them. Runs before the sample data tour, which replaces the data.
    func testBringYourOwnFiles() throws {
        let own = app.buttons["I have files"]
        XCTAssertTrue(own.waitForExistence(timeout: 20), "The welcome screen doesn't offer your own files")
        own.tap()
        let choose = app.buttons["Choose files"]
        XCTAssertTrue(choose.waitForExistence(timeout: 10), "The import screen never appeared")
        settle()
        snapshot("Import, what works")
        choose.tap()
        let add = app.buttons["Import"]
        XCTAssertTrue(add.waitForExistence(timeout: 10), "The example files weren't read")
        settle()
        snapshot("Import, files checked")
        add.tap()
        let open = app.buttons["Open my dashboards"]
        XCTAssertTrue(open.waitForExistence(timeout: 20), "The import didn't finish")
        settle()
        snapshot("Import, finished")
        open.tap()

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 20), "The tab bar never appeared after importing")
        settle(2)
        // The example files end in October 2026, so Home opens there.
        XCTAssertTrue(labelled("October 2026").waitForExistence(timeout: 5), "Home didn't open on the latest month with golf")
        snapshot("Own files, Home")
        tabBar.buttons["Rounds"].tap()
        settle()
        XCTAssertTrue(labelled("Example Links").waitForExistence(timeout: 10), "The imported rounds aren't listed")
        snapshot("Own files, Rounds")
        tabBar.buttons["Practice"].tap()
        settle()
        XCTAssertTrue(labelled("12 shots").waitForExistence(timeout: 10), "The imported session isn't listed")
        snapshot("Own files, Practice")

        // The switch in Settings.
        app.buttons["Settings"].firstMatch.tap()
        XCTAssertTrue(labelled("Sync with TrackMan").waitForExistence(timeout: 10), "Settings has no data source choice")
        XCTAssertTrue(app.buttons["Import files"].firstMatch.exists, "Settings can't import more files")
        settle()
        assertRunning(after: "opening Settings with your own files")
        snapshot("Own files, Settings")

        // Export: every imported file comes back out.
        let export = app.buttons["Export your data"].firstMatch
        for _ in 0..<8 where !(export.exists && export.isHittable) { app.swipeUp() }
        XCTAssertTrue(export.waitForExistence(timeout: 5), "Settings has no export")
        settle()
        snapshot("Settings, Export your data")
        export.tap()
        for name in ["practice-shots.csv", "rounds.csv", "holes.csv", "handicap.csv"] {
            XCTAssertTrue(labelled(name).waitForExistence(timeout: 10), "The export has no \(name)")
        }
        settle()
        snapshot("Export, files ready")
        let share = app.buttons["Save or share"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 5), "The export can't be shared")
        share.tap()
        settle(3)
        assertRunning(after: "sharing the export")
        snapshot("Export, share sheet")
    }

    /// A practice session exported from Garmin Golf is recognized and added.
    func testGarminFile() throws {
        app.terminate()
        app.launchArguments += ["-importGarminExample", "YES"]
        app.launch()
        let own = app.buttons["I have files"]
        XCTAssertTrue(own.waitForExistence(timeout: 20), "The welcome screen doesn't offer your own files")
        own.tap()
        let choose = app.buttons["Choose files"]
        XCTAssertTrue(choose.waitForExistence(timeout: 10), "The import screen never appeared")
        choose.tap()
        XCTAssertTrue(labelled("Garmin Golf: 8 practice shots").waitForExistence(timeout: 10), "The Garmin file wasn't recognized")
        settle()
        snapshot("Garmin import, file checked")
        app.buttons["Import"].tap()
        let open = app.buttons["Open my dashboards"]
        XCTAssertTrue(open.waitForExistence(timeout: 20), "The import didn't finish")
        settle()
        assertRunning(after: "importing a Garmin session")
        // What gets stored is checked in ImportTests: the lists here can
        // still hold sample data from other tests.
        snapshot("Garmin import, finished")
    }

    /// From sample data to your own: the banner, then an import that takes
    /// the samples' place.
    func testAddMineFromSampleData() throws {
        let sample = app.buttons["Try with sample data"]
        XCTAssertTrue(sample.waitForExistence(timeout: 20), "The welcome screen never appeared")
        sample.tap()
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 20), "The tab bar never appeared after choosing sample data")
        settle(3)
        // Leave a sample round open: adding your own has to close it.
        tabBar.buttons["Rounds"].tap()
        let round = app.buttons.matching(NSPredicate(format: "label CONTAINS ' holes'")).firstMatch
        XCTAssertTrue(round.waitForExistence(timeout: 10), "Rounds has no rounds on sample data")
        XCTAssertTrue(app.buttons["Add mine"].firstMatch.exists, "Rounds doesn't say it's sample golf")
        round.tap()
        settle(2)
        tabBar.buttons["Home"].tap()
        settle()
        XCTAssertTrue(labelled("This is sample golf").waitForExistence(timeout: 5), "Home doesn't say it's sample golf")
        XCTAssertTrue(labelled("Three things to try").exists, "Home suggests nothing to try")
        app.buttons["Add mine"].firstMatch.tap()
        let files = app.buttons["I have files"]
        XCTAssertTrue(files.waitForExistence(timeout: 10), "Add mine opened nothing")
        settle()
        snapshot("Add your golf")
        files.tap()
        let choose = app.buttons["Choose files"]
        XCTAssertTrue(choose.waitForExistence(timeout: 10), "The import screen never appeared")
        choose.tap()
        let add = app.buttons["Import"]
        XCTAssertTrue(add.waitForExistence(timeout: 10), "The example files weren't read")
        add.tap()
        let open = app.buttons["Open my dashboards"]
        XCTAssertTrue(open.waitForExistence(timeout: 20), "The import didn't finish")
        open.tap()
        settle(3)
        assertRunning(after: "replacing sample data")
        XCTAssertFalse(labelled("This is sample golf").exists, "The sample banner stayed after importing")
        XCTAssertTrue(labelled("3 all time").waitForExistence(timeout: 5), "Sample rounds are mixed in with the imported ones")
        XCTAssertTrue(labelled("October 2026").exists, "Home didn't open on the latest month with golf")
        snapshot("Sample data replaced by own files")
        tabBar.buttons["Rounds"].tap()
        XCTAssertTrue(labelled("Example Links").waitForExistence(timeout: 10), "The imported rounds aren't listed")
        assertRunning(after: "opening Rounds once its sample round was gone")
    }

    /// No TrackMan and no files: type in a round, fix it, then delete it.
    func testStartFreshWithATypedRound() throws {
        let fresh = app.buttons["I'm starting fresh"]
        XCTAssertTrue(fresh.waitForExistence(timeout: 20), "The welcome screen has no way to start fresh")
        // The splash covers the buttons at first: a tap then goes nowhere.
        waitUntilHittable(fresh)
        for _ in 0..<3 where !fresh.isHittable { app.swipeUp() }
        fresh.tap()
        XCTAssertTrue(app.navigationBars["Add a round"].waitForExistence(timeout: 20),
                      "The round form never appeared. On screen: \(onScreen)")
        let score = app.textFields["Score"]
        XCTAssertTrue(score.waitForExistence(timeout: 10), "The round form has no score. On screen: \(onScreen)")
        let spoken = score.label
        XCTAssertFalse(app.buttons["Save"].firstMatch.isEnabled, "A round can be saved without a score")
        type("Typed Links", into: app.textFields["Course"])
        type("88", into: score)
        settle()
        snapshot("Add a round")
        app.buttons["Save"].firstMatch.tap()
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 20), "Saving a round didn't open the dashboards")
        settle(2)
        snapshot("Typed round, Home")
        tabBar.buttons["Rounds"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Typed Links'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "The typed round isn't listed")
        XCTAssertTrue(app.buttons["Add a round"].firstMatch.exists, "Rounds has no way to add another")
        row.tap()
        let edit = app.buttons["Edit or delete"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 10), "A typed round can't be changed")
        settle()
        XCTAssertFalse(labelled("Pull down to refresh").exists, "A typed round offers to load hole scores")
        snapshot("Typed round")
        edit.tap()
        app.buttons["Edit round"].firstMatch.tap()
        XCTAssertTrue(app.textFields["Putts"].waitForExistence(timeout: 10), "The edit form never appeared")
        type("34", into: app.textFields["Putts"])
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(labelled("1.9 per hole").waitForExistence(timeout: 10), "The change wasn't saved")
        settle()
        edit.tap()
        app.buttons["Delete round"].firstMatch.tap()
        let confirm = app.alerts.buttons["Delete"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "Deleting doesn't ask first")
        confirm.tap()
        settle(3)
        assertRunning(after: "deleting a typed round")
        XCTAssertFalse(row.exists, "The deleted round is still listed")
        XCTAssertEqual(spoken, "Score", "VoiceOver misreads the score field")
    }

    /// Home during a first TrackMan sync, when it fails and when the account
    /// is empty. CI can't sign in, so `-sampleFirstSync` stands in.
    func testFirstTrackManSync() throws {
        // Never synced, whatever earlier tests left, so the app syncs at once.
        let plain = app.launchArguments + ["-lastSynced", "never"]
        for (stage, title) in [("loading", "Getting your golf from TrackMan"),
                               ("error", "Couldn't load your golf"),
                               ("empty", "No golf in your TrackMan account yet")] {
            app.terminate()
            app.launchArguments = plain + ["-sampleFirstSync", stage]
            app.launch()
            XCTAssertTrue(labelled(title).waitForExistence(timeout: 20), "Home doesn't show the \(stage) first sync")
            settle()
            snapshot("First sync, \(stage)")
        }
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
            if tab == "Feed" {
                answerBirthday(month: "6", year: "1985")
                XCTAssertTrue(labelled("Share rounds with friends").waitForExistence(timeout: 5),
                              "An adult didn't get past the Feed's age check")
                snapshot("Feed, sign in")
                let rules = labelled("Feed rules")
                for _ in 0..<4 where !(rules.exists && rules.isHittable) { app.swipeUp() }
                XCTAssertTrue(rules.waitForExistence(timeout: 5), "Feed sign-in doesn't mention the rules")
                settle()
                snapshot("Feed, rules")
            }
        }

        // Swings: the tile and its page count practice and rounds.
        tabBar.buttons["Home"].tap()
        settle()
        let swings = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] 'Swings this month' OR label BEGINSWITH[c] 'Swings in '")).firstMatch
        XCTAssertTrue(swings.waitForExistence(timeout: 5), "Home has no swings tile")
        swings.tap()
        settle()
        assertRunning(after: "opening swings")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label MATCHES '[1-9][0-9]* sessions, [1-9][0-9]* rounds'")).firstMatch
                        .waitForExistence(timeout: 5), "Round swings aren't counted")
        snapshot("Swings, practice and rounds")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        settle()

        // Target practice: a simulator session that isn't a round. Entering
        // the pin distances shows the misses at each one.
        tabBar.buttons["Practice"].tap()
        settle()
        let target = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Target practice'")).firstMatch
        for _ in 0..<8 where !(target.exists && target.isHittable) { app.swipeUp() }
        XCTAssertTrue(target.waitForExistence(timeout: 5), "Practice has no target practice session")
        target.tap()
        settle()
        assertRunning(after: "opening a target practice session")
        snapshot("Target practice session")
        let misses = app.buttons["Misses by distance"].firstMatch
        XCTAssertTrue(misses.waitForExistence(timeout: 5), "The session has no misses by distance")
        misses.tap()
        settle()
        let pins = app.textFields.matching(NSPredicate(format: "label BEGINSWITH 'Pin distance'"))
        XCTAssertTrue(pins.firstMatch.waitForExistence(timeout: 5), "There's nowhere to enter a pin distance")
        for (index, yards) in ["90", "120", "155"].enumerated() where index < pins.count {
            pins.element(boundBy: index).tap()
            pins.element(boundBy: index).typeText(yards)
        }
        app.buttons["Done"].firstMatch.tap()
        settle()
        assertRunning(after: "entering pin distances")
        snapshot("Target practice, pin distances")
        let result = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'typical miss'")).firstMatch
        for _ in 0..<4 where !result.exists { app.swipeUp() }
        XCTAssertTrue(result.waitForExistence(timeout: 5), "Entering pin distances showed no misses")
        app.swipeUp()
        settle()
        snapshot("Target practice, misses by distance")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        settle()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        settle()

        // Progress, with strokes shown as handicaps: the card keeps to one
        // line, and the page it opens says the handicaps allow for how hard
        // each course plays.
        tabBar.buttons["Progress"].tap()
        settle()
        var handicapSegment = app.segmentedControls.buttons["Handicap"].firstMatch
        if !handicapSegment.waitForExistence(timeout: 5) { handicapSegment = app.buttons["Handicap"].firstMatch }
        XCTAssertTrue(handicapSegment.waitForExistence(timeout: 10), "Progress has no strokes gained / handicap picker")
        handicapSegment.tap()
        settle()
        app.swipeUp()
        settle()
        assertRunning(after: "showing strokes as handicaps")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'overall, from '")).firstMatch
                        .waitForExistence(timeout: 5), "The handicap view doesn't say what it adds up to")
        snapshot("Progress, handicaps")
        app.swipeDown()
        settle()
        // Tap the card by its title: its middle is the picker and the bars.
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Where you lose strokes'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5), "Progress has no strokes card")
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.08)).tap()
        settle()
        XCTAssertTrue(app.navigationBars["Where you lose strokes"].waitForExistence(timeout: 10),
                      "Tapping the strokes card didn't open its page")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'how hard each course plays'")).firstMatch
                        .waitForExistence(timeout: 5), "The handicap view doesn't allow for course difficulty")
        snapshot("Where you lose strokes, handicaps")
        for _ in 0..<5 { app.swipeUp() }
        settle()
        snapshot("Where you lose strokes, notes")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        settle()
        let strokesSegment = app.segmentedControls.buttons["Strokes gained"].firstMatch
        if strokesSegment.exists { strokesSegment.tap() } else { app.buttons["Strokes gained"].firstMatch.tap() }
        settle()

        // Personal records: the card on Progress, every record, then the
        // practice shot that set one.
        let recordsCard = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Personal records'")).firstMatch
        for _ in 0..<6 where !(recordsCard.exists && recordsCard.isHittable) { app.swipeUp() }
        XCTAssertTrue(recordsCard.waitForExistence(timeout: 5), "Progress has no personal records")
        app.swipeUp() // Clear of the tab bar.
        settle()
        snapshot("Progress, personal records")
        recordsCard.tap()
        XCTAssertTrue(app.navigationBars["Personal records"].waitForExistence(timeout: 10), "Tapping personal records didn't open them")
        XCTAssertTrue(labelled("Best round, 18 holes").waitForExistence(timeout: 5), "There's no best round")
        settle()
        assertRunning(after: "opening personal records")
        snapshot("Personal records")
        let speed = labelled("Highest club speed")
        for _ in 0..<4 where !(speed.exists && speed.isHittable) { app.swipeUp() }
        XCTAssertTrue(speed.waitForExistence(timeout: 5), "There's no club speed record")
        app.swipeUp()
        settle()
        snapshot("Personal records, speed and distance")
        labelled("Longest practice drive").tap()
        XCTAssertTrue(app.navigationBars["Driver"].waitForExistence(timeout: 10), "The longest practice drive didn't open its shot")
        settle()
        assertRunning(after: "opening a record's shot")
        snapshot("Personal records, longest practice drive")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        settle()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        settle()

        // Handicap badges: sample rounds in the handicap average say
        // Counted, the others Not counted, each with its differential.
        tabBar.buttons["Rounds"].tap()
        settle()
        for label in ["Counted toward handicap, differential", "Not counted toward handicap, differential"] {
            let badge = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
            for _ in 0..<6 where !badge.exists { app.swipeUp() }
            XCTAssertTrue(badge.waitForExistence(timeout: 5), "No round says \(label)")
        }
        settle()
        snapshot("Rounds, handicap badges")
        for _ in 0..<6 { app.swipeDown() }
        settle()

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

        // The same hole with practice shots laid over it, first off the tee.
        let pattern = app.buttons["Shot pattern"].firstMatch
        XCTAssertTrue(pattern.waitForExistence(timeout: 5), "The hole map can't switch to the shot pattern")
        pattern.tap()
        let teePattern = labelled("percent finish on the fairway")
        XCTAssertTrue(teePattern.waitForExistence(timeout: 10), "The tee shot pattern shows no fairway percentage")
        settle()
        assertRunning(after: "opening the shot pattern")
        snapshot("Shot pattern, tee shot")
        let aim = app.sliders["Aim"].firstMatch
        for _ in 0..<4 where !(aim.exists && aim.isHittable) { app.swipeUp() }
        XCTAssertTrue(aim.waitForExistence(timeout: 5), "The shot pattern has no aim")
        XCTAssertEqual(aim.value as? String, "straight", "The aim doesn't start straight")
        // Held before dragging: on a slow machine the page can take a quick
        // drag as a scroll, or be still scrolling, and the thumb stays put.
        settle()
        for _ in 0..<3 where aim.value as? String == "straight" {
            aim.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.3, thenDragTo: aim.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)))
            settle()
        }
        XCTAssertTrue((aim.value as? String)?.hasSuffix("left") == true, "Moving the aim left didn't: \(aim.value ?? "nil")")
        XCTAssertTrue(labelled("Best aim").exists, "The shot pattern suggests no aim")
        snapshot("Shot pattern, aim moved")
        let approach = app.buttons["Approach"].firstMatch
        for _ in 0..<4 where !(approach.exists && approach.isHittable) { app.swipeDown() }
        XCTAssertTrue(approach.waitForExistence(timeout: 5), "The shot pattern has no approach")
        approach.tap()
        XCTAssertTrue(labelled("percent finish on the green").waitForExistence(timeout: 5), "The approach pattern shows no green percentage")
        settle()
        assertRunning(after: "switching to the approach")
        snapshot("Shot pattern, approach")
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
        // People must be told that the coach is an AI.
        let coachNote = labelled("The coach is an AI")
        for _ in 0..<6 where !(coachNote.exists && coachNote.isHittable) { app.swipeUp() }
        XCTAssertTrue(coachNote.waitForExistence(timeout: 5), "Settings doesn't say the coach is an AI")
        settle()
        snapshot("Settings, Ask the coach")
        // The App Store requires the privacy policy and a contact in the app.
        let contact = labelled("Email us")
        for _ in 0..<8 where !(contact.exists && contact.isHittable) { app.swipeUp() }
        XCTAssertTrue(contact.waitForExistence(timeout: 5), "Settings has no contact")
        XCTAssertTrue(labelled("Privacy policy").exists, "Settings has no privacy policy link")
        settle()
        snapshot("Settings, About")
    }

    /// Star a round and a practice session, show only those, then take a
    /// star off.
    func testStarredRoundsAndPractices() throws {
        let sample = app.buttons["Try with sample data"]
        XCTAssertTrue(sample.waitForExistence(timeout: 20), "The welcome screen never appeared")
        sample.tap()
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 20), "The tab bar never appeared after choosing sample data")
        settle(3)

        // A round, with the star on its page.
        tabBar.buttons["Rounds"].tap()
        settle()
        let filter = app.segmentedControls.buttons["Starred"].firstMatch
        XCTAssertTrue(filter.waitForExistence(timeout: 10), "Rounds has no Starred filter")
        filter.tap()
        XCTAssertTrue(labelled("No starred rounds yet").waitForExistence(timeout: 5), "Rounds were starred from the start")
        settle()
        snapshot("Rounds, nothing starred")
        app.segmentedControls.buttons["All"].firstMatch.tap()
        let rounds = app.buttons.matching(NSPredicate(format: "label CONTAINS ' holes'"))
        XCTAssertTrue(rounds.firstMatch.waitForExistence(timeout: 10), "Rounds has no rounds on sample data")
        rounds.firstMatch.tap()
        let add = app.navigationBars.buttons["Add star"].firstMatch
        let remove = app.navigationBars.buttons["Remove star"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10), "The round page has no star")
        add.tap()
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "Tapping the star didn't star the round")
        settle()
        snapshot("Round, starred")
        app.navigationBars.buttons["Rounds"].tap()
        settle()
        filter.tap()
        settle()
        XCTAssertEqual(rounds.count, 1, "Starred should list only the starred round")
        snapshot("Rounds, starred")

        // Taking the star off keeps the page open, though its row is gone.
        rounds.firstMatch.tap()
        XCTAssertTrue(remove.waitForExistence(timeout: 10), "The starred round didn't open")
        remove.tap()
        XCTAssertTrue(add.waitForExistence(timeout: 5), "Taking the star off closed the round")
        settle()
        app.navigationBars.buttons["Rounds"].tap()
        XCTAssertTrue(labelled("No starred rounds yet").waitForExistence(timeout: 5), "The round kept its star")

        // A practice session, by swiping its row.
        tabBar.buttons["Practice"].tap()
        settle()
        let sessions = app.buttons.matching(NSPredicate(format: "label MATCHES '.*[0-9]+ shots.*'"))
        for _ in 0..<4 where !(sessions.firstMatch.exists && sessions.firstMatch.isHittable) { app.swipeUp() }
        XCTAssertTrue(sessions.firstMatch.waitForExistence(timeout: 5), "Practice has no sessions on sample data")
        scrollClearOfTabBar(sessions.firstMatch)
        sessions.firstMatch.swipeRight()
        let swipe = app.buttons["Add star"].firstMatch
        if swipe.waitForExistence(timeout: 3) { swipe.tap() } // A long swipe stars it by itself.
        settle()
        for _ in 0..<4 where !(filter.exists && filter.isHittable) { app.swipeDown() }
        XCTAssertTrue(filter.waitForExistence(timeout: 5), "Practice has no Starred filter")
        filter.tap()
        settle()
        XCTAssertEqual(sessions.count, 1, "Starred should list only the starred session")
        assertRunning(after: "filtering to starred sessions")
        snapshot("Practice, starred")
        scrollClearOfTabBar(sessions.firstMatch)
        sessions.firstMatch.swipeRight()
        let undo = app.buttons["Remove star"].firstMatch
        if undo.waitForExistence(timeout: 3) { undo.tap() }
        XCTAssertTrue(labelled("No starred sessions yet").waitForExistence(timeout: 5), "The session kept its star")
    }

    /// Copies a practice shot and a course shot as prompts for another AI:
    /// pick what to ask, edit it, copy it.
    func testCopyShotPrompt() throws {
        let sample = app.buttons["Try with sample data"]
        XCTAssertTrue(sample.waitForExistence(timeout: 20), "The welcome screen never appeared")
        sample.tap()
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 20), "The tab bar never appeared after choosing sample data")
        settle(3)

        // A practice shot: the first one in the first session.
        tabBar.buttons["Practice"].tap()
        settle()
        let session = app.buttons.matching(NSPredicate(format: "label MATCHES '.*[0-9]+ shots.*'")).firstMatch
        for _ in 0..<6 where !(session.exists && session.isHittable) { app.swipeUp() }
        XCTAssertTrue(session.waitForExistence(timeout: 5), "Practice has no sessions on sample data")
        session.tap()
        settle()
        let practiceShot = app.buttons["session-shot-1"]
        for _ in 0..<8 where !(practiceShot.exists && practiceShot.isHittable) { app.swipeUp() }
        XCTAssertTrue(practiceShot.waitForExistence(timeout: 5), "The session lists no shots")
        practiceShot.tap()
        scrollToPromptButton()
        snapshot("Shot, copy as an AI prompt")
        app.buttons["Copy as an AI prompt"].firstMatch.tap()

        let prompt = app.textViews["Prompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 10), "The prompt never appeared")
        settle()
        let explain = prompt.value as? String ?? ""
        XCTAssertTrue(explain.contains("Explain the golf shot below"), "The prompt has no question: \(explain)")
        XCTAssertTrue(explain.contains("- Carry: "), "The prompt has no numbers: \(explain)")
        XCTAssertTrue(explain.contains("(usual "), "The prompt doesn't compare with other shots: \(explain)")
        snapshot("Prompt, explain it")
        app.buttons["Copy"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Copied"].waitForExistence(timeout: 5), "Copying didn't say it worked")
        settle()
        snapshot("Prompt, copied")

        // Another question, then an edit that survives switching away.
        app.segmentedControls.buttons["What to practice"].firstMatch.tap()
        settle()
        XCTAssertTrue((prompt.value as? String)?.contains("two drills") == true, "Switching what to ask didn't change the prompt")
        XCTAssertTrue(app.buttons["Copy"].firstMatch.exists, "A new prompt still says it was copied")
        snapshot("Prompt, what to practice")
        app.segmentedControls.buttons["Your question"].firstMatch.tap()
        settle()
        prompt.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        prompt.typeText("EDITED")
        settle()
        assertRunning(after: "editing the prompt")
        snapshot("Prompt, editing")
        app.segmentedControls.buttons["Explain it"].firstMatch.tap()
        app.segmentedControls.buttons["Your question"].firstMatch.tap()
        settle()
        XCTAssertTrue((prompt.value as? String)?.contains("EDITED") == true, "Switching what to ask lost the edit")
        app.buttons["Reset"].firstMatch.tap()
        settle()
        XCTAssertTrue((prompt.value as? String)?.contains("EDITED") == false, "Reset kept the edit")
        app.navigationBars.buttons["Done"].firstMatch.tap()
        settle()

        // A shot on a course hole says where it was hit from.
        tabBar.buttons["Rounds"].tap()
        settle()
        let round = app.buttons.matching(NSPredicate(format: "label CONTAINS ' holes'")).firstMatch
        XCTAssertTrue(round.waitForExistence(timeout: 10), "Rounds has no rounds on sample data")
        round.tap()
        settle(2)
        let hole = app.buttons["hole-4"]
        for _ in 0..<10 where !(hole.exists && hole.isHittable) { app.swipeUp() }
        XCTAssertTrue(hole.waitForExistence(timeout: 5), "The round page has no hole list")
        hole.tap()
        settle()
        let holeShot = app.buttons["hole-shot-1"]
        for _ in 0..<6 where !(holeShot.exists && holeShot.isHittable) { app.swipeUp() }
        XCTAssertTrue(holeShot.waitForExistence(timeout: 5), "The hole's first shot doesn't open")
        holeShot.tap()
        scrollToPromptButton()
        app.buttons["Copy as an AI prompt"].firstMatch.tap()
        XCTAssertTrue(prompt.waitForExistence(timeout: 10), "The course shot's prompt never appeared")
        settle()
        let course = prompt.value as? String ?? ""
        XCTAssertTrue(course.contains("shot 1 on a par "), "The prompt doesn't say which shot it was: \(course)")
        XCTAssertTrue(course.contains("Hit from: tee"), "The prompt doesn't say where it was hit from: \(course)")
        snapshot("Prompt, course shot")
    }

    /// Scrolls a shot's page to its prompt button.
    private func scrollToPromptButton() {
        settle(4) // The ball flight replays first.
        let copy = app.buttons["Copy as an AI prompt"].firstMatch
        for _ in 0..<6 where !(copy.exists && copy.isHittable) { app.swipeUp() }
        XCTAssertTrue(copy.waitForExistence(timeout: 5), "The shot's page has no prompt button")
        settle()
    }

    /// Settings > Send feedback: write an idea and send it. The made-up
    /// sender stands in for the server.
    func testSendFeedback() throws {
        app.terminate()
        app.launchArguments += ["-sampleFeedback", "YES"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        XCTAssertTrue(sample.waitForExistence(timeout: 20), "The welcome screen never appeared")
        sample.tap()
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 20), "No Settings button on Home")
        settle(3)
        settings.tap()
        let feedback = app.buttons["Send feedback"].firstMatch
        XCTAssertTrue(feedback.waitForExistence(timeout: 10), "Settings has no Send feedback")
        settle()
        feedback.tap()

        let message = app.descendants(matching: .any)["feedbackMessage"].firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 10), "The feedback form never appeared")
        settle()
        snapshot("Feedback, empty form")
        app.segmentedControls.buttons["Idea"].firstMatch.tap()
        type("Show my best nine holes of the year.", into: message)
        type("golfer@example.com", into: app.textFields["Email (optional)"])
        let send = app.buttons["Send"].firstMatch
        for _ in 0..<4 where !(send.exists && send.isHittable) { app.swipeUp() }
        XCTAssertTrue(labelled("Sent with your message").exists, "The form doesn't show what else is sent")
        settle()
        snapshot("Feedback, ready to send")
        send.tap()
        XCTAssertTrue(labelled("Thanks, we got it").waitForExistence(timeout: 10), "Sending didn't say it worked")
        settle()
        assertRunning(after: "sending feedback")
        snapshot("Feedback, sent")
        app.buttons["Back to Settings"].firstMatch.tap()
        XCTAssertTrue(feedback.waitForExistence(timeout: 5), "Back to Settings didn't go back")
    }

    /// A child is turned away from the Feed, before any sign-up form, and
    /// the answer sticks.
    func testFeedAgeCheckTurnsChildrenAway() throws {
        let sample = app.buttons["Try with sample data"]
        XCTAssertTrue(sample.waitForExistence(timeout: 20), "The welcome screen never appeared")
        sample.tap()
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 20), "The tab bar never appeared after choosing sample data")
        tabBar.buttons["Feed"].tap()
        settle()
        XCTAssertFalse(app.textFields["Email"].exists, "Sign-up shows before the age check")
        let year = Calendar(identifier: .gregorian).component(.year, from: Date()) - 10
        answerBirthday(month: "1", year: String(year))
        let turnedAway = labelled("isn't available to you yet")
        XCTAssertTrue(turnedAway.waitForExistence(timeout: 5), "A ten-year-old got past the Feed's age check")
        snapshot("Feed, too young")
        tabBar.buttons["Home"].tap()
        settle()
        tabBar.buttons["Feed"].tap()
        XCTAssertTrue(turnedAway.waitForExistence(timeout: 5), "The age check asked again")
    }

    /// The feed's leaderboard, on a made-up feed because CI can't sign in.
    /// Switching to net reorders it.
    func testFeedLeaderboard() throws {
        app.terminate()
        app.launchArguments += ["-sampleFeed", "YES"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        XCTAssertTrue(sample.waitForExistence(timeout: 20), "The welcome screen never appeared")
        sample.tap()
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 20), "The tab bar never appeared after choosing sample data")
        settle(3)
        tabBar.buttons["Feed"].tap()
        answerBirthday(month: "6", year: "1985")
        XCTAssertTrue(labelled("Maya Test").waitForExistence(timeout: 10), "The sample feed has no posts")
        settle()
        snapshot("Feed, posts")

        app.buttons["Leaderboard"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Net"].firstMatch.waitForExistence(timeout: 10), "The leaderboard has no gross / net switch")
        app.buttons["Gross"].firstMatch.tap() // The app remembers the last choice.
        XCTAssertTrue(labelled("Maya Test").waitForExistence(timeout: 10), "Friends aren't on the leaderboard")
        settle()
        XCTAssertLessThan(labelled("Maya Test").frame.minY, labelled("Sam Test").frame.minY, "Gross should put Maya's 79 above Sam's 88")
        snapshot("Leaderboard, gross")

        app.buttons["Net"].firstMatch.tap()
        settle()
        XCTAssertLessThan(labelled("Sam Test").frame.minY, labelled("Maya Test").frame.minY, "Net should put Sam's 69 above Maya's 74")
        XCTAssertTrue(labelled("share a net score").exists, "A friend without a net score isn't marked")
        XCTAssertTrue(app.switches["Share your net score"].firstMatch.exists, "The net board doesn't offer to share your net score")
        assertRunning(after: "ranking by net")
        snapshot("Leaderboard, net")

        labelled("Sam Test").tap()
        XCTAssertTrue(app.navigationBars["Sam Test"].waitForExistence(timeout: 10), "Tapping a friend didn't open their round")
        settle()
        snapshot("Leaderboard, a friend's round")
    }

    /// Compete, on the made-up feed: answer a dare, watch a result, settle a
    /// doubtful round, and dare friends to beat one of your own.
    func testCompete() throws {
        app.terminate()
        app.launchArguments += ["-sampleFeed", "YES", "-challengesWatched", "()", "-challengesNotThese", "()"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        XCTAssertTrue(sample.waitForExistence(timeout: 20), "The welcome screen never appeared")
        sample.tap()
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 20), "The tab bar never appeared after choosing sample data")
        settle(3)
        XCTAssertTrue(labelled("see how it went").waitForExistence(timeout: 10), "Home doesn't say a challenge result is in")
        snapshot("Home, challenge result waiting")

        // A dare at the top of the feed. Accepting opens the number to beat.
        tabBar.buttons["Feed"].tap()
        answerBirthday(month: "6", year: "1985")
        XCTAssertTrue(labelled("Maya Test dares you to beat 43").waitForExistence(timeout: 10), "The feed doesn't show the dare")
        settle()
        snapshot("Feed, a dare")
        app.buttons["Accept"].firstMatch.tap()
        XCTAssertTrue(labelled("Shoot this or better to win").waitForExistence(timeout: 10), "Accepting didn't show the number to beat")
        settle()
        assertRunning(after: "accepting a challenge")
        snapshot("Challenge, number to beat")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        settle()
        let takeOn = app.buttons["Take it on"].firstMatch
        for _ in 0..<4 where !(takeOn.exists && takeOn.isHittable) { app.swipeUp() }
        XCTAssertTrue(takeOn.waitForExistence(timeout: 5), "A friend's round can't be taken on")
        snapshot("Feed, take it on")
        for _ in 0..<4 { app.swipeDown() }
        settle()

        // The list, then a result played back hole by hole.
        app.buttons["Compete"].firstMatch.tap()
        let waiting = labelled("Maya against you: see how it went")
        XCTAssertTrue(waiting.waitForExistence(timeout: 10), "Compete doesn't list the finished challenge")
        settle()
        snapshot("Compete")
        for _ in 0..<6 where !waiting.isHittable { app.swipeUp() }
        waiting.tap()
        let watch = app.buttons["See how it went"].firstMatch
        XCTAssertTrue(watch.waitForExistence(timeout: 10), "The challenge doesn't offer the replay")
        watch.tap()
        let play = app.buttons["Play the match"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 10), "The replay never appeared")
        settle()
        snapshot("Replay, before")
        play.tap()
        settle(3)
        snapshot("Replay, under way")
        let skip = app.buttons["Skip to the end"].firstMatch
        if skip.exists { skip.tap() }
        XCTAssertTrue(labelled("You beat Maya by 1 on the last hole").waitForExistence(timeout: 20), "The replay didn't finish on the result")
        settle()
        snapshot("Replay, result")
        app.buttons["Done"].firstMatch.tap()
        settle()
        snapshot("Challenge, finished")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        settle()

        // A round whose course name is close, but not the same.
        let asking = labelled("Is this the round?")
        for _ in 0..<6 where !(asking.exists && asking.isHittable) { app.swipeUp() }
        XCTAssertTrue(asking.waitForExistence(timeout: 5), "No challenge asks about a close match")
        asking.tap()
        let yes = app.buttons["Yes, count it"].firstMatch
        XCTAssertTrue(yes.waitForExistence(timeout: 10), "The challenge doesn't ask about the round")
        settle()
        snapshot("Challenge, is this the one")
        yes.tap()
        XCTAssertTrue(watch.waitForExistence(timeout: 10), "Counting the round didn't finish the challenge")
        watch.tap()
        XCTAssertTrue(labelled("There's no replay").waitForExistence(timeout: 10), "A result without hole scores doesn't say why there's no replay")
        settle()
        snapshot("Result without a replay")
        app.buttons["Done"].firstMatch.tap()
        settle()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        settle()

        // Dare friends from a round's page.
        tabBar.buttons["Rounds"].tap()
        settle()
        let round = app.buttons.matching(NSPredicate(format: "label CONTAINS ' holes'")).firstMatch
        XCTAssertTrue(round.waitForExistence(timeout: 10), "Rounds has no rounds on sample data")
        round.tap()
        let challenge = app.buttons["Challenge friends to beat it"].firstMatch
        XCTAssertTrue(challenge.waitForExistence(timeout: 10), "The round page can't challenge friends")
        settle()
        snapshot("Round, challenge friends")
        challenge.tap()
        let friend = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Sam Test'")).firstMatch
        XCTAssertTrue(friend.waitForExistence(timeout: 10), "There's nobody to challenge")
        friend.tap()
        settle()
        snapshot("Challenge friends")
        app.navigationBars.buttons["Send"].firstMatch.tap()
        XCTAssertTrue(challenge.waitForExistence(timeout: 10), "Sending didn't go back to the round")
        settle()
        tabBar.buttons["Feed"].tap()
        settle()
        for _ in 0..<4 { app.swipeDown() }
        let sent = labelled("Beat your ")
        for _ in 0..<6 where !(sent.exists && sent.isHittable) { app.swipeUp() }
        XCTAssertTrue(sent.waitForExistence(timeout: 5), "The new challenge isn't in Compete")
        settle()
        assertRunning(after: "challenging a friend")
        snapshot("Compete, challenge sent")
    }

    /// Forgot password, on the made-up feed: ask for a code, get it wrong,
    /// then choose a new password and land in the feed.
    func testFeedPasswordReset() throws {
        app.terminate()
        app.launchArguments += ["-sampleFeed", "YES", "-sampleFeedSignedOut", "YES"]
        app.launch()
        let sample = app.buttons["Try with sample data"]
        XCTAssertTrue(sample.waitForExistence(timeout: 20), "The welcome screen never appeared")
        sample.tap()
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 20), "The tab bar never appeared after choosing sample data")
        settle(3)
        tabBar.buttons["Feed"].tap()
        answerBirthday(month: "6", year: "1985")

        let signIn = app.segmentedControls.buttons["Sign in"].firstMatch
        XCTAssertTrue(signIn.waitForExistence(timeout: 10), "The Feed has no Sign in choice")
        signIn.tap()
        let forgot = app.buttons["Forgot password?"].firstMatch
        XCTAssertTrue(forgot.waitForExistence(timeout: 5), "Sign in has no Forgot password")
        for _ in 0..<4 where !forgot.isHittable { app.swipeUp() }
        settle()
        snapshot("Feed, forgot password")
        forgot.tap()

        let email = app.textFields["Account email"]
        XCTAssertTrue(email.waitForExistence(timeout: 10), "The reset doesn't ask for an email")
        email.tap()
        email.typeText("golfer@example.com")
        settle()
        snapshot("Password reset, email")
        app.buttons["Email me a code"].firstMatch.tap()

        let code = app.textFields["Code from the email"]
        XCTAssertTrue(code.waitForExistence(timeout: 10), "The reset doesn't ask for the code")
        code.tap()
        code.typeText("000000")
        let password = app.secureTextFields["New password (8+ characters)"]
        password.tap()
        password.typeText("fairway-and-green")
        let save = app.buttons["Save password"].firstMatch
        save.tap()
        XCTAssertTrue(labelled("wrong or has expired").waitForExistence(timeout: 5), "A wrong code was accepted")
        settle()
        snapshot("Password reset, wrong code")

        code.tap()
        code.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + "123456")
        save.tap()
        XCTAssertTrue(labelled("Maya Test").waitForExistence(timeout: 10), "The new password didn't open the feed")
        settle()
        assertRunning(after: "resetting the password")
        snapshot("Password reset, signed in")
    }

    // MARK: - Helpers

    private func answerBirthday(month: String, year: String) {
        let monthField = app.textFields["Month (1 to 12)"]
        XCTAssertTrue(monthField.waitForExistence(timeout: 10), "The Feed doesn't ask for a birthday")
        type(month, into: monthField)
        let yearField = app.textFields["Year (4 digits)"]
        type(year, into: yearField)
        app.buttons["Continue"].firstMatch.tap()
        settle()
    }

    /// Taps a field and types once it has the keyboard. On a slow runner the
    /// first tap can land while the screen is still moving, so it taps again.
    private func type(_ text: String, into field: XCUIElement) {
        let focused = NSPredicate(format: "hasKeyboardFocus == true")
        for _ in 0..<3 {
            field.tap()
            let ready = XCTNSPredicateExpectation(predicate: focused, object: field)
            if XCTWaiter().wait(for: [ready], timeout: 5) == .completed { break }
        }
        field.typeText(text)
    }

    private func waitUntilHittable(_ element: XCUIElement, timeout: TimeInterval = 15) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: element)
        _ = XCTWaiter().wait(for: [ready], timeout: timeout)
    }

    /// Everything on screen, on one line: CI's log keeps only the first line
    /// of a failure.
    private var onScreen: String {
        app.debugDescription.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " | ")
    }

    /// Scrolls a row up from behind the tab bar. A sideways swipe that
    /// touches the bar changes tabs instead of opening the row's actions.
    private func scrollClearOfTabBar(_ row: XCUIElement) {
        let bar = app.tabBars.firstMatch
        for _ in 0..<3 where row.exists && row.frame.maxY > bar.frame.minY {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
            from.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
            settle()
        }
    }

    /// Anything on screen whose label contains `text`.
    private func labelled(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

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
