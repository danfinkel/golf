import XCTest
@testable import TrackManKit

final class HandicapRoundsTests: XCTestCase {
    private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    func testUpdateInTheAverageMarksItsRoundCounted() {
        let rounds = [HandicapRounds.Round(id: "r1", date: date("2026-11-01T14:00:00Z")),
                      HandicapRounds.Round(id: "r2", date: date("2026-11-08T14:00:00Z"))]
        let updates = [HandicapRounds.Update(id: "u1", date: date("2026-11-01T18:30:00Z"), scoreDifferential: 14.2, isInAverage: true)]
        let result = HandicapRounds.statuses(rounds: rounds, updates: updates)
        XCTAssertEqual(result["r1"], .counted(scoreDifferential: 14.2))
        XCTAssertEqual(result["r2"], .notCounted(scoreDifferential: nil))
    }

    func testUpdateOutsideTheAverageIsNotCounted() {
        // Both rounds updated the handicap; only one is in the average.
        let rounds = [HandicapRounds.Round(id: "good", date: date("2026-11-01T14:00:00Z")),
                      HandicapRounds.Round(id: "bad", date: date("2026-11-08T14:00:00Z"))]
        let updates = [HandicapRounds.Update(id: "u1", date: date("2026-11-01T18:00:00Z"), scoreDifferential: 12.1, isInAverage: true),
                       HandicapRounds.Update(id: "u2", date: date("2026-11-08T18:00:00Z"), scoreDifferential: 24.8, isInAverage: false)]
        let result = HandicapRounds.statuses(rounds: rounds, updates: updates)
        XCTAssertEqual(result["good"], .counted(scoreDifferential: 12.1))
        XCTAssertEqual(result["bad"], .notCounted(scoreDifferential: 24.8))
    }

    func testUnknownAverageSaysNothing() {
        let rounds = [HandicapRounds.Round(id: "r1", date: date("2026-11-01T14:00:00Z"))]
        let updates = [HandicapRounds.Update(id: "u1", date: date("2026-11-01T18:00:00Z"), isInAverage: nil)]
        XCTAssertTrue(HandicapRounds.statuses(rounds: rounds, updates: updates).isEmpty)
    }

    func testTwoRoundsOneDayOnlyTheLaterCounts() {
        let rounds = [HandicapRounds.Round(id: "nine", date: date("2026-11-01T09:00:00Z")),
                      HandicapRounds.Round(id: "eighteen", date: date("2026-11-01T13:00:00Z"))]
        let updates = [HandicapRounds.Update(id: "u1", date: date("2026-11-01T17:00:00Z"), isInAverage: true)]
        let result = HandicapRounds.statuses(rounds: rounds, updates: updates)
        XCTAssertEqual(result["eighteen"], .counted(scoreDifferential: nil))
        XCTAssertEqual(result["nine"], .notCounted(scoreDifferential: nil))
    }

    func testEachRoundTakesAtMostOneUpdate() {
        let rounds = [HandicapRounds.Round(id: "a", date: date("2026-11-01T09:00:00Z")),
                      HandicapRounds.Round(id: "b", date: date("2026-11-01T13:00:00Z"))]
        let updates = [HandicapRounds.Update(id: "u1", date: date("2026-11-01T12:00:00Z"), isInAverage: true),
                       HandicapRounds.Update(id: "u2", date: date("2026-11-01T18:00:00Z"), isInAverage: true)]
        let result = HandicapRounds.statuses(rounds: rounds, updates: updates)
        XCTAssertEqual(result["a"], .counted(scoreDifferential: nil))
        XCTAssertEqual(result["b"], .counted(scoreDifferential: nil))
    }

    func testBackToBackRoundsKeepTheirOwnUpdates() {
        // The first round's update is posted after the second round started.
        let rounds = [HandicapRounds.Round(id: "first", date: date("2026-12-27T14:00:00Z")),
                      HandicapRounds.Round(id: "second", date: date("2026-12-27T14:30:00Z"))]
        let updates = [HandicapRounds.Update(id: "u1", date: date("2026-12-27T14:33:00Z"), scoreDifferential: 21.4, isInAverage: false),
                       HandicapRounds.Update(id: "u2", date: date("2026-12-27T15:02:00Z"), scoreDifferential: 11.8, isInAverage: true)]
        let result = HandicapRounds.statuses(rounds: rounds, updates: updates)
        XCTAssertEqual(result["first"], .notCounted(scoreDifferential: 21.4))
        XCTAssertEqual(result["second"], .counted(scoreDifferential: 11.8))
    }

    func testOneUpdateForTwoRoundsGoesToTheScoreThatFits() {
        // Only one of two nines was eligible, and its update came late.
        // From a 14 handicap, +5 rates near 7.7 and +12 near 20.3.
        let rounds = [HandicapRounds.Round(id: "good", date: date("2026-12-27T14:00:00Z"), toPar: 5, holesPlayed: 9, courseHandicap: 17),
                      HandicapRounds.Round(id: "bad", date: date("2026-12-27T14:30:00Z"), toPar: 12, holesPlayed: 9, courseHandicap: 17)]
        func result(differential: Double) -> [String: HandicapRounds.Status] {
            HandicapRounds.statuses(rounds: rounds, updates: [
                HandicapRounds.Update(id: "u", date: date("2026-12-27T15:05:00Z"), scoreDifferential: differential,
                                      isInAverage: true, previousHandicap: 14)])
        }
        XCTAssertEqual(result(differential: 8.1)["good"], .counted(scoreDifferential: 8.1))
        XCTAssertEqual(result(differential: 8.1)["bad"], .notCounted(scoreDifferential: nil))
        XCTAssertEqual(result(differential: 19.6)["bad"], .counted(scoreDifferential: 19.6))
        XCTAssertEqual(result(differential: 19.6)["good"], .notCounted(scoreDifferential: nil))
    }

    func testUpdatesDatedJustBeforeTheirRoundsStart() {
        // Scores, course handicaps and differentials from a real weekend.
        let rounds = [HandicapRounds.Round(id: "scioto", date: date("2026-12-26T15:00:00Z"), toPar: 16, holesPlayed: 18, courseHandicap: 11),
                      HandicapRounds.Round(id: "kettle brook", date: date("2026-12-27T15:00:00Z"), toPar: 9, holesPlayed: 9, courseHandicap: 12),
                      HandicapRounds.Round(id: "sea island", date: date("2026-12-27T15:30:00Z"), toPar: 4, holesPlayed: 9, courseHandicap: 9)]
        let updates = [HandicapRounds.Update(id: "u1", date: date("2026-12-26T17:00:00Z"), scoreDifferential: 16.0, isInAverage: false, previousHandicap: 11.8),
                       HandicapRounds.Update(id: "u2", date: date("2026-12-27T14:59:00Z"), scoreDifferential: 14.7, isInAverage: false, previousHandicap: 11.8),
                       HandicapRounds.Update(id: "u3", date: date("2026-12-27T15:29:00Z"), scoreDifferential: 10.7, isInAverage: true, previousHandicap: 11.9)]
        let result = HandicapRounds.statuses(rounds: rounds, updates: updates)
        XCTAssertEqual(result["scioto"], .notCounted(scoreDifferential: 16.0))
        XCTAssertEqual(result["kettle brook"], .notCounted(scoreDifferential: 14.7))
        XCTAssertEqual(result["sea island"], .counted(scoreDifferential: 10.7))
    }

    func testAnEntryWithoutADifferentialTakesNoRound() {
        let rounds = [HandicapRounds.Round(id: "first", date: date("2026-12-27T14:00:00Z")),
                      HandicapRounds.Round(id: "second", date: date("2026-12-27T14:30:00Z"))]
        let updates = [HandicapRounds.Update(id: "u1", date: date("2026-12-27T15:00:00Z"), scoreDifferential: 10.7, isInAverage: true),
                       HandicapRounds.Update(id: "u2", date: date("2026-12-27T15:10:00Z"), isInAverage: false)]
        let result = HandicapRounds.statuses(rounds: rounds, updates: updates)
        XCTAssertEqual(result["second"], .counted(scoreDifferential: 10.7))
        XCTAssertEqual(result["first"], .notCounted(scoreDifferential: nil))
    }

    func testUpdateTooLongAfterTheRoundDoesNotMatch() {
        let rounds = [HandicapRounds.Round(id: "r1", date: date("2026-11-01T14:00:00Z"))]
        // An older update so the history reaches back past this round.
        let updates = [HandicapRounds.Update(id: "u0", date: date("2026-10-01T14:00:00Z"), isInAverage: true),
                       HandicapRounds.Update(id: "u1", date: date("2026-11-05T14:00:00Z"), isInAverage: true)]
        XCTAssertEqual(HandicapRounds.statuses(rounds: rounds, updates: updates)["r1"], .notCounted(scoreDifferential: nil))
    }

    func testNoHistoryOrRoundsBeforeHistorySayNothing() {
        let old = HandicapRounds.Round(id: "old", date: date("2026-01-01T14:00:00Z"))
        XCTAssertTrue(HandicapRounds.statuses(rounds: [old], updates: []).isEmpty)
        let updates = [HandicapRounds.Update(id: "u1", date: date("2026-06-01T18:00:00Z"), isInAverage: true)]
        XCTAssertNil(HandicapRounds.statuses(rounds: [old], updates: updates)["old"])
    }
}
