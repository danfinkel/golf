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
        XCTAssertEqual(result["r2"], .notCounted)
    }

    func testUpdateOutsideTheAverageIsNotCounted() {
        // Both rounds updated the handicap; only one is in the average.
        let rounds = [HandicapRounds.Round(id: "good", date: date("2026-11-01T14:00:00Z")),
                      HandicapRounds.Round(id: "bad", date: date("2026-11-08T14:00:00Z"))]
        let updates = [HandicapRounds.Update(id: "u1", date: date("2026-11-01T18:00:00Z"), scoreDifferential: 12.1, isInAverage: true),
                       HandicapRounds.Update(id: "u2", date: date("2026-11-08T18:00:00Z"), scoreDifferential: 24.8, isInAverage: false)]
        let result = HandicapRounds.statuses(rounds: rounds, updates: updates)
        XCTAssertEqual(result["good"], .counted(scoreDifferential: 12.1))
        XCTAssertEqual(result["bad"], .notCounted)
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
        XCTAssertEqual(result["nine"], .notCounted)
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

    func testUpdateTooLongAfterTheRoundDoesNotMatch() {
        let rounds = [HandicapRounds.Round(id: "r1", date: date("2026-11-01T14:00:00Z"))]
        // An older update so the history reaches back past this round.
        let updates = [HandicapRounds.Update(id: "u0", date: date("2026-10-01T14:00:00Z"), isInAverage: true),
                       HandicapRounds.Update(id: "u1", date: date("2026-11-05T14:00:00Z"), isInAverage: true)]
        XCTAssertEqual(HandicapRounds.statuses(rounds: rounds, updates: updates)["r1"], .notCounted)
    }

    func testNoHistoryOrRoundsBeforeHistorySayNothing() {
        let old = HandicapRounds.Round(id: "old", date: date("2026-01-01T14:00:00Z"))
        XCTAssertTrue(HandicapRounds.statuses(rounds: [old], updates: []).isEmpty)
        let updates = [HandicapRounds.Update(id: "u1", date: date("2026-06-01T18:00:00Z"), isInAverage: true)]
        XCTAssertNil(HandicapRounds.statuses(rounds: [old], updates: updates)["old"])
    }
}
