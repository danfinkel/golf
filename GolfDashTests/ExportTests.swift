import SwiftData
import TrackManKit
import XCTest
@testable import GolfDash

/// Settings > Export your data: what's written can be read back.
@MainActor
final class ExportTests: XCTestCase {
    private var sync: SyncService!

    override func setUp() async throws { sync = SyncService() }

    override func tearDown() async throws {
        // Clears the last import time and handicap from the settings.
        let container = try makeContainer()
        sync.clearCache(context: container.mainContext)
    }

    private func makeContainer() throws -> ModelContainer {
        let schema = Schema(versionedSchema: AppSchemaV4.self)
        return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }

    private func export(_ container: ModelContainer) throws -> [ImportFile] {
        try container.mainContext.save()
        return try DataExport.write(from: container).map {
            ImportFile(name: $0.name, text: try String(contentsOf: $0.url, encoding: .utf8))
        }
    }

    private func csvs(_ files: [ImportFile]) -> [ImportFile] { files.filter { $0.name.hasSuffix(".csv") } }

    func testAnEmptyStoreHasNoFiles() throws {
        XCTAssertTrue(try DataExport.write(from: makeContainer()).isEmpty)
    }

    func testImportedDataSurvivesExportAndImport() throws {
        let phone = try makeContainer()
        _ = try sync.importFiles(CSVImporter.read(ImportExamples.files), context: phone.mainContext)
        let files = try export(phone)
        XCTAssertEqual(files.map(\.name), ["practice-shots.csv", "rounds.csv", "holes.csv", "handicap.csv"])
        let result = CSVImporter.read(files)
        XCTAssertEqual(result.files.compactMap(\.problem), [])
        XCTAssertNil(result.assumedUnits, "Every exported column should name its unit")

        // The same phone already has all of it.
        XCTAssertEqual(try sync.importFiles(result, context: phone.mainContext),
                       .init(sessions: 0, shots: 0, rounds: 0, handicaps: 0, alreadyHere: 4))

        // A new phone gets all of it.
        let other = try makeContainer()
        XCTAssertEqual(try sync.importFiles(result, context: other.mainContext),
                       .init(sessions: 1, shots: 12, rounds: 3, handicaps: 3, alreadyHere: 0))
        let byDate = FetchDescriptor<StoredRound>(sortBy: [SortDescriptor(\.date)])
        let before = try phone.mainContext.fetch(byDate), after = try other.mainContext.fetch(byDate)
        XCTAssertEqual(after.map(\.id), before.map(\.id))
        XCTAssertEqual(after.map(\.grossScore), before.map(\.grossScore))
        XCTAssertEqual(after.map(\.putts), before.map(\.putts))
        XCTAssertEqual(after.last?.holes.count, 9)
        let shots = FetchDescriptor<StoredShot>()
        let carries = try [phone, other].map { try $0.mainContext.fetch(shots).inHitOrder.compactMap(\.carry) }
        XCTAssertEqual(carries[0].count, 12)
        for (a, b) in zip(carries[0], carries[1]) { XCTAssertEqual(a, b, accuracy: 0.01) }
    }

    func testTrackManDataIsWrittenAndNotDoubled() throws {
        let phone = try makeContainer()
        let context = phone.mainContext
        let day = Date(timeIntervalSince1970: 1_790_000_000)

        let round = StoredRound(id: "round-1", date: day)
        round.courseName = "Pine, Old Course"
        round.grossScore = 85
        round.toPar = 13
        round.holesPlayed = 18
        round.isCompleted = true
        let drive = Scorecard.HoleShot(shotNumber: 1, club: "Driver", launchLie: "Tee", finalLie: "Fairway",
                                       measurement: .init(ballSpeed: 65, carry: 210, distanceFromPin: 140))
        round.holesData = try JSONEncoder().encode([Scorecard.Hole(holeNumber: 1, par: 4, grossScore: 5, shots: [drive])])
        context.insert(round)

        let stroke = try JSONDecoder().decode(
            Stroke.self, from: Data(#"{"club": "7Iron", "measurement": {"ballSpeed": 47, "carry": 139}}"#.utf8))
        // The second session is TrackMan's copy of the round, not practice.
        for (id, roundID) in [("range-1", nil), ("copy-1", "round-1")] as [(String, String?)] {
            let session = StoredActivity(id: id, typename: "VirtualRangeSessionActivity", date: day.addingTimeInterval(-86_400))
            session.strokeCount = 1
            session.shotsFetched = true
            session.roundID = roundID
            context.insert(session)
            context.insert(StoredShot(activityID: id, index: 0, sessionDate: session.date, stroke: stroke))
        }
        let plus = HandicapRecord(id: "hcp-1", createdAt: nil, hcpNew: -1.2, scoreDifferential: nil)
        context.insert(StoredHandicap(record: plus, date: day, value: -1.2))
        context.insert(StoredRoutine(name: "Wedges", drills: []))
        for id in ["round-1", "range-1", "not-here"] { try StoredStar.toggle(id, in: context) }

        let files = try export(phone)
        XCTAssertEqual(files.map(\.name), ["practice-shots.csv", "rounds.csv", "holes.csv", "round-shots.csv",
                                           "handicap.csv", "practice-routines.json"])
        let practice = try XCTUnwrap(CSVTable(files[0].text))
        XCTAssertEqual(practice.rows.count, 1, "A round's copy isn't practice")
        XCTAssertTrue(files[3].text.contains("Tee,Fairway"))
        XCTAssertTrue(files[4].text.contains("+1.2"))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let made = try decoder.decode(DataExport.PracticeData.self, from: Data(files[5].text.utf8))
        XCTAssertEqual(made.routines.map(\.name), ["Wedges"])
        XCTAssertEqual(made.starredRounds, ["round-1"])
        XCTAssertEqual(made.starredSessions, [CSVImporter.exportedSessionID("range-1")])

        let result = CSVImporter.read(csvs(files))
        XCTAssertEqual(result.rounds.first?.course?.displayName, "Pine, Old Course")
        XCTAssertEqual(result.handicaps.first?.hcpNew, -1.2)
        XCTAssertEqual(result.shotCount, 1, "Shots in rounds aren't practice")
        XCTAssertEqual(try sync.importFiles(result, context: context),
                       .init(sessions: 0, shots: 0, rounds: 0, handicaps: 0, alreadyHere: 2))
    }
}
