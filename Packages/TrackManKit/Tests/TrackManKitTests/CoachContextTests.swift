import XCTest
@testable import TrackManKit

final class CoachContextTests: XCTestCase {
    private func round(id: String, date: String, gross: Int, toPar: Int, holesPlayed: Int = 18, putts: Int = 36,
                       drive: Double = 220) -> RoundFacts {
        let holes = (1...holesPlayed).map { n in
            Scorecard.Hole(holeNumber: n, par: 4, distance: 350, grossScore: 5, putts: 2)
        }
        return RoundFacts(id: id, date: utc(date), isCompleted: true, courseName: "Pine Hills", teeName: "Blue",
                          holesPlayed: holesPlayed, grossScore: gross, toPar: toPar, courseHandicap: 12.4,
                          outScore: 45, inScore: 45, fairwaysHit: 7, fairwaysLeft: 4, fairwaysRight: 3,
                          greensInRegulation: 6, putts: putts, birdies: 1, pars: 6, bogeys: 8,
                          driveAverageMeters: drive, driveMaxMeters: drive + 30, holes: holes)
    }

    func testRoundContextHasTheRoundAndItsBaseline() {
        let this = round(id: "r1", date: "2026-11-20T15:00:00Z", gross: 90, toPar: 18)
        let earlier = [round(id: "r2", date: "2026-11-10T15:00:00Z", gross: 86, toPar: 14, putts: 32),
                       round(id: "r3", date: "2026-11-01T15:00:00Z", gross: 44, toPar: 8, holesPlayed: 9, putts: 18)]
        let text = CoachContext.round(this, baseline: earlier + [this])

        XCTAssertTrue(text.contains("THIS ROUND: Pine Hills, Blue tees"))
        XCTAssertTrue(text.contains("Score 90 (+18 to par)"))
        XCTAssertTrue(text.contains("putts per hole 2.00"))
        XCTAssertTrue(text.contains("fairways hit 50% (7 hit, 4 missed left, 3 missed right)"))
        XCTAssertTrue(text.contains("Holes: 1: par 4 score 5 putts 2 383 yd"))
        // The round itself is left out of its own baseline.
        XCTAssertTrue(text.contains("BASELINE: the player's 2 other recent rounds"))
        XCTAssertTrue(text.contains("18-hole score average 86.0 over 1 rounds."))
        XCTAssertTrue(text.contains("9-hole score average 44.0 over 1 rounds."))
        // (14 + 8) over 27 holes, per 18: +14.7. Putts (32 + 18) / 27 = 1.85.
        XCTAssertTrue(text.contains("to par per 18 holes +14.7"))
        XCTAssertTrue(text.contains("putts per hole 1.85"))
        XCTAssertFalse(text.contains("r1"), "no TrackMan ids")
    }

    func testRoundContextWithoutBaselineSaysSo() {
        let this = round(id: "r1", date: "2026-11-20T15:00:00Z", gross: 90, toPar: 18)
        XCTAssertTrue(CoachContext.round(this, baseline: [this]).contains("BASELINE: no other rounds yet."))
    }

    private func shot(_ session: String, _ club: String, carry: Double, side: Double, path: Double) -> ShotRecord {
        ShotRecord(sessionID: session, date: utc("2026-11-20T15:00:00Z"), club: club,
                   values: [.carry: carry, .carrySide: side, .clubPath: path, .ballSpeed: 50])
    }

    func testPracticeContextComparesEachClubToItsBaseline() {
        let session = [shot("s1", "7Iron", carry: 140, side: 2, path: 1),
                       shot("s1", "7Iron", carry: 150, side: 4, path: 3),
                       shot("s1", "Driver", carry: 220, side: -10, path: -2)]
        let baseline = [shot("s0", "7Iron", carry: 150, side: 0, path: 0),
                        shot("s0", "7Iron", carry: 150, side: 0, path: 0)] + session
        let text = CoachContext.practice(kind: "RANGE_PRACTICE", date: utc("2026-11-20T15:00:00Z"),
                                         shots: session, baseline: baseline)

        XCTAssertTrue(text.contains("THIS SESSION: Range practice"))
        XCTAssertTrue(text.contains("3 shots."))
        XCTAssertTrue(text.contains("player's 1 other sessions"), "the session itself is not its own baseline")
        XCTAssertTrue(text.contains("7 Iron: 2 shots [baseline 2 shots]"))
        // 145 m = 158.6 yd, spread 5 m = 5.5 yd; baseline 150 m = 164 yd, no spread.
        XCTAssertTrue(text.contains("  Carry: 159 yd ± 5 [164 yd ± 0]"))
        XCTAssertTrue(text.contains("  Club path: 2.0° ± 1.0 [0.0° ± 0.0]"))
        XCTAssertTrue(text.contains("Driver: 1 shots, no baseline"))
        XCTAssertTrue(text.contains("  Carry side: -10.9 yd (left)"))
        // The 7 iron (more shots) comes before the driver.
        XCTAssertLessThan(text.range(of: "7 Iron")!.lowerBound, text.range(of: "Driver")!.lowerBound)
    }

    func testCompactSummariesDropDetailForTheOnDeviceModel() {
        let this = round(id: "r1", date: "2026-11-20T15:00:00Z", gross: 90, toPar: 18)
        let compactRound = CoachContext.round(this, baseline: [this], compact: true)
        XCTAssertFalse(compactRound.contains("Holes:"))
        XCTAssertTrue(compactRound.contains("Score 90"))

        let clubs = ["Driver", "3Wood", "5Iron", "7Iron", "9Iron", "PitchingWedge"]
        let shots = clubs.enumerated().flatMap { index, club in
            (0...index).map { _ in shot("s1", club, carry: 100, side: 0, path: 0) }
        }
        let compactSession = CoachContext.practice(kind: nil, date: utc("2026-11-20T15:00:00Z"),
                                                   shots: shots, baseline: [], compact: true)
        XCTAssertTrue(compactSession.contains("Showing the 4 most-hit of 6 clubs."))
        XCTAssertTrue(compactSession.contains("Pitching Wedge: 6 shots"))
        XCTAssertFalse(compactSession.contains("Driver:"), "the least-hit clubs are left out")
        XCTAssertTrue(CoachContext.practice(kind: nil, date: utc("2026-11-20T15:00:00Z"), shots: shots, baseline: [])
            .contains("Driver: 1 shots"))
    }

    func testSuggestedQuestionsNameTheMainClub() {
        XCTAssertEqual(CoachContext.suggestedQuestions(forPracticeClubs: ["7Iron"])[1], "How consistent was my 7 Iron?")
    }
}
