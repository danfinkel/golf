import SwiftData
import TrackManKit
import XCTest
@testable import GolfDash

/// TrackMan's copies of rounds must leave practice, and real practice must stay.
@MainActor
final class SessionSortingTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }
    private let date = Date(timeIntervalSince1970: 1_797_000_000)

    override func setUp() async throws {
        let schema = Schema(versionedSchema: AppSchemaV4.self)
        container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }

    private func addRound(_ id: String, carries: [Double]) throws {
        let round = StoredRound(id: id, date: date)
        let shots = carries.map {
            Scorecard.HoleShot(shotNumber: 1, club: "7Iron", measurement: .init(carry: $0))
        }
        round.holesData = try JSONEncoder().encode([Scorecard.Hole(holeNumber: 1, par: 4, grossScore: 4, shots: shots)])
        context.insert(round)
    }

    @discardableResult
    private func addSession(_ id: String, carries: [Double]) throws -> StoredActivity {
        let session = StoredActivity(id: id, typename: "SimulatorSessionActivity", date: date.addingTimeInterval(-1500))
        session.kind = "SIMULATOR"
        session.strokeCount = carries.count
        session.shotsFetched = true
        context.insert(session)
        for (index, carry) in carries.enumerated() {
            let json = #"{"club":"7Iron","measurement":{"carry":\#(carry)}}"#
            let stroke = try JSONDecoder().decode(Stroke.self, from: Data(json.utf8))
            context.insert(StoredShot(activityID: id, index: index, sessionDate: session.date, stroke: stroke))
        }
        return session
    }

    func testRoundCopiesLeavePracticeAndPracticeStays() throws {
        try addRound("round", carries: [126.65, 73.33, 90.1])
        let copy = try addSession("copy", carries: [73.33, 126.65, 90.1])
        let practice = try addSession("practice", carries: [55.2, 61.7])
        try SessionSorting.run(context: context)

        XCTAssertEqual(copy.roundID, "round")
        XCTAssertNil(practice.roundID)
        XCTAssertEqual(practice.label, "Target practice")
        let shots = try context.fetch(FetchDescriptor<StoredShot>())
        XCTAssertEqual(Set(shots.map(\.activityID)), ["practice"])
    }

    func testAGradedSessionKeepsItsShots() throws {
        try addRound("round", carries: [126.65, 73.33])
        let session = try addSession("graded", carries: [126.65, 73.33])
        context.insert(StoredRoutineRun(routine: StoredRoutine(name: "Wedges", drills: []), activity: session))
        try SessionSorting.run(context: context)
        XCTAssertNil(session.roundID)
        XCTAssertEqual(try context.fetch(FetchDescriptor<StoredShot>()).count, 2)
    }

    func testAPickedThemeComesBackAfterSigningInAgain() throws {
        StoredTargetPractice.record(for: "practice", in: context).theme = SimulatorTheme.other.rawValue
        let session = try addSession("practice", carries: [55.2])
        try SessionSorting.run(context: context)
        XCTAssertEqual(session.label, "Simulator")
    }

    func testAStarOnARoundsCopyMovesToTheRound() throws {
        try addRound("round", carries: [126.65, 73.33])
        try addSession("copy", carries: [73.33, 126.65])
        try StoredStar.toggle("copy", in: context)
        try SessionSorting.run(context: context)
        XCTAssertEqual(try context.fetch(FetchDescriptor<StoredStar>()).itemIDs, ["round"])
    }

    func testStarsToggleAndOutliveTheSyncedData() throws {
        try addRound("round", carries: [])
        func stars() throws -> Set<String> { try context.fetch(FetchDescriptor<StoredStar>()).itemIDs }
        try StoredStar.toggle("round", in: context)
        XCTAssertEqual(try stars(), ["round"])
        try StoredStar.toggle("round", in: context)
        XCTAssertEqual(try stars(), [])
        try StoredStar.toggle("round", in: context)
        // Signing out deletes the rounds; signing back in downloads them again.
        SyncService().clearCache(context: context)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<StoredRound>()), 0)
        XCTAssertEqual(try stars(), ["round"])
    }

    func testShotsAreInTheOrderHit() throws {
        func shot(_ index: Int, _ seconds: TimeInterval) throws -> StoredShot {
            let stroke = try JSONDecoder().decode(Stroke.self, from: Data(#"{"club":"7Iron"}"#.utf8))
            return StoredShot(activityID: "a", index: index, sessionDate: date.addingTimeInterval(seconds), stroke: stroke)
        }
        let shots = [try shot(0, 30), try shot(2, 10), try shot(1, 10)]
        XCTAssertEqual(shots.inHitOrder.map(\.indexInSession), [1, 2, 0])
    }
}
