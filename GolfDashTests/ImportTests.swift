import SwiftData
import TrackManKit
import XCTest
@testable import GolfDash

/// Importing a player's own CSV files into the on-device store.
@MainActor
final class ImportTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }
    private var sync: SyncService!

    override func setUp() async throws {
        let schema = Schema(versionedSchema: AppSchemaV4.self)
        container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        sync = SyncService()
    }

    override func tearDown() async throws {
        // Also clears the last import time and handicap from the settings.
        sync.clearCache(context: context)
    }

    private func count<Model: PersistentModel>(_ type: Model.Type) throws -> Int {
        try context.fetchCount(FetchDescriptor<Model>())
    }

    func testImportingTwiceAddsNothingTwice() throws {
        let result = CSVImporter.read(ImportExamples.files)
        let first = try sync.importFiles(result, context: context)
        XCTAssertEqual(first, .init(sessions: 1, shots: 12, rounds: 3, handicaps: 3, alreadyHere: 0))
        XCTAssertEqual(sync.handicap, 12.2)

        let second = try sync.importFiles(result, context: context)
        XCTAssertEqual(second, .init(sessions: 0, shots: 0, rounds: 0, handicaps: 0, alreadyHere: 4))
        XCTAssertEqual(try count(StoredRound.self), 3)
        XCTAssertEqual(try count(StoredActivity.self), 1)
        XCTAssertEqual(try count(StoredShot.self), 12)
        XCTAssertEqual(try count(StoredHandicap.self), 3)
    }

    func testGarminSessionIsStored() throws {
        let result = CSVImporter.read([ImportExamples.garmin], options: ImportOptions(dayFirst: false))
        let summary = try sync.importFiles(result, context: context)
        XCTAssertEqual(summary, .init(sessions: 1, shots: 8, rounds: 0, handicaps: 0, alreadyHere: 0))
        XCTAssertEqual(try context.fetch(FetchDescriptor<StoredActivity>()).map(\.strokeCount), [8])
        XCTAssertEqual(try count(StoredShot.self), 8)
    }

    /// Typed rounds can't be imported again, so removing files leaves them.
    func testTypedRoundIsKeptWhenFilesAreRemoved() throws {
        _ = try sync.importFiles(CSVImporter.read(ImportExamples.files), context: context)
        let typed = TypedRound(date: Date(), course: "Typed Links", score: 88, putts: 34)
        XCTAssertEqual(try sync.importFiles(typed.result(), context: context).rounds, 1)
        try sync.removeImported(context: context)
        let round = try XCTUnwrap(try context.fetch(FetchDescriptor<StoredRound>()).first)
        XCTAssertEqual(try count(StoredRound.self), 1)
        XCTAssertEqual(round.courseName, "Typed Links")
        XCTAssertTrue(round.isFinished)

        // Editing clears what's left blank.
        try sync.update(round, to: TypedRound(date: round.date, course: "Typed Links", score: 87), context: context)
        XCTAssertEqual(round.grossScore, 87)
        XCTAssertNil(round.putts)
        try sync.deleteTyped(round.id, context: context)
        XCTAssertEqual(try count(StoredRound.self), 0)
    }

    func testHolesImportedAfterRoundsFillThemIn() throws {
        _ = try sync.importFiles(CSVImporter.read([ImportExamples.files[1]]), context: context)
        _ = try sync.importFiles(CSVImporter.read([ImportExamples.files[2]]), context: context)
        let rounds = try context.fetch(FetchDescriptor<StoredRound>(sortBy: [SortDescriptor(\.date)]))
        XCTAssertEqual(rounds.count, 3)
        XCTAssertEqual(rounds.last?.holes.count, 9)
        XCTAssertEqual(rounds.last?.grossScore, 41)
        XCTAssertEqual(rounds.last?.fairwaysHit, 4, "The rounds file's stats should stay")
    }

    func testWhatTrackManSyncedIsKeptAndNotDoubled() throws {
        let result = CSVImporter.read(ImportExamples.files)
        let card = try XCTUnwrap(result.rounds.first)
        let date = try XCTUnwrap(card.date)
        let synced = StoredRound(id: "trackman-1", date: date)
        context.insert(synced)
        synced.update(from: card, date: date)
        try context.save()

        let summary = try sync.importFiles(result, context: context)
        XCTAssertEqual(summary.rounds, 2)
        XCTAssertEqual(summary.alreadyHere, 1)

        try sync.removeImported(context: context)
        XCTAssertEqual(try context.fetch(FetchDescriptor<StoredRound>()).map(\.id), ["trackman-1"])
        XCTAssertEqual(try count(StoredActivity.self), 0)
        XCTAssertEqual(try count(StoredShot.self), 0)
        XCTAssertNil(sync.handicap)
    }
}
