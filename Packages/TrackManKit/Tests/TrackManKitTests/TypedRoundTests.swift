import XCTest
@testable import TrackManKit

final class TypedRoundTests: XCTestCase {
    private let played = TrackManDate.parse("2026-12-27T15:00:00Z")!

    func testBecomesAFinishedRound() {
        let card = TypedRound(date: played, course: " Example Links ", score: 88, putts: 34).scorecard(id: TypedRound.newID())
        XCTAssertTrue(CSVImporter.isImported(card.id))
        XCTAssertTrue(TypedRound.isTyped(card.id))
        XCTAssertEqual(card.course?.displayName, "Example Links")
        XCTAssertEqual(card.date, played)
        XCTAssertEqual(card.toPar, 16)
        XCTAssertEqual(card.numberOfHolesPlayed, 18)
        XCTAssertEqual(card.isCompleted, true)
        XCTAssertEqual(card.stat?.numberOfPutts, 34)
        XCTAssertNil(card.stat?.greenInRegulation, "What wasn't typed stays unknown")
    }

    func testProblems() {
        XCTAssertNotNil(TypedRound(date: played).problem, "A score is needed")
        XCTAssertNil(TypedRound(date: played, score: 88).problem)
        XCTAssertNil(TypedRound(date: played, holes: 9, par: 36, score: 41).problem)
        XCTAssertNotNil(TypedRound(date: played, holes: 9, par: 72, score: 41).problem)
        XCTAssertNotNil(TypedRound(date: played, score: 8).problem)
        XCTAssertNotNil(TypedRound(date: played, score: 88, putts: 89).problem)
        XCTAssertNotNil(TypedRound(date: played, score: 88, greens: 19).problem)
        XCTAssertNotNil(TypedRound(date: played, score: 88, handicap: 80).problem)
    }

    func testHandicap() {
        XCTAssertEqual(TypedRound.handicap(from: "12.4"), 12.4)
        XCTAssertEqual(TypedRound.handicap(from: "12,4"), 12.4)
        XCTAssertEqual(TypedRound.handicap(from: "+1.2"), -1.2)
        XCTAssertNil(TypedRound.handicap(from: "scratch"))
        let result = TypedRound(date: played, score: 88, handicap: 12.4).result()
        XCTAssertEqual(result.handicaps.map(\.hcpNew), [12.4])
        XCTAssertTrue(TypedRound(date: played, score: 88).result().handicaps.isEmpty)
    }

    /// An exported typed round carries its id, which has to survive.
    func testExportedRoundKeepsItsID() {
        let id = TypedRound.newID()
        let file = ImportFile(name: "rounds.csv", text: "round id,date,course,par,score\n\(id),2026-12-27,Example Links,72,88")
        XCTAssertEqual(CSVImporter.read([file]).rounds.map(\.id), [id])
    }
}
