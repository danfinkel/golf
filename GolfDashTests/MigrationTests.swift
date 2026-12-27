import SwiftData
import XCTest
@testable import GolfDash

/// Data saved by an older version must still open: routines and graded runs
/// live only on the phone.
final class MigrationTests: XCTestCase {
    func testVersion1StoreOpensWithEverythingKept() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("test.store")

        try autoreleasepool {
            let schema = Schema(versionedSchema: AppSchemaV1.self)
            let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let context = ModelContext(container)
            let entry = AppSchemaV1.StoredHandicap(id: "h1", date: Date(timeIntervalSince1970: 1_700_000_000), value: 14.2)
            entry.scoreDifferential = 12.5
            context.insert(entry)
            let session = AppSchemaV1.StoredActivity(id: "a1", typename: "SimulatorSessionActivity", date: Date(timeIntervalSince1970: 1_700_000_000))
            session.shotsFetched = true
            context.insert(session)
            context.insert(StoredRoutine(name: "Wedges", drills: []))
            try context.save()
        }

        let schema = Schema(versionedSchema: AppSchemaV4.self)
        let container = try ModelContainer(for: schema, migrationPlan: AppMigrationPlan.self,
                                           configurations: ModelConfiguration(schema: schema, url: url))
        let context = ModelContext(container)
        let history = try context.fetch(FetchDescriptor<StoredHandicap>())
        XCTAssertEqual(history.map(\.id), ["h1"])
        XCTAssertEqual(history.first?.value, 14.2)
        XCTAssertEqual(history.first?.scoreDifferential, 12.5)
        XCTAssertNil(history.first?.isInAverage)
        let sessions = try context.fetch(FetchDescriptor<StoredActivity>())
        XCTAssertEqual(sessions.map(\.id), ["a1"])
        XCTAssertEqual(sessions.first?.shotsFetched, true)
        XCTAssertNil(sessions.first?.roundID)
        XCTAssertTrue(try context.fetch(FetchDescriptor<StoredTargetPractice>()).isEmpty)
        XCTAssertEqual(try context.fetch(FetchDescriptor<StoredRoutine>()).map(\.name), ["Wedges"])
        XCTAssertTrue(try context.fetch(FetchDescriptor<StoredStar>()).isEmpty)
    }

    /// What's on phones today, before stars.
    func testVersion3StoreOpensAndTakesStars() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("test.store")

        try autoreleasepool {
            let schema = Schema(versionedSchema: AppSchemaV3.self)
            let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let context = ModelContext(container)
            context.insert(StoredRound(id: "r1", date: Date(timeIntervalSince1970: 1_700_000_000)))
            context.insert(StoredRoutine(name: "Wedges", drills: []))
            try context.save()
        }

        let schema = Schema(versionedSchema: AppSchemaV4.self)
        let container = try ModelContainer(for: schema, migrationPlan: AppMigrationPlan.self,
                                           configurations: ModelConfiguration(schema: schema, url: url))
        let context = ModelContext(container)
        XCTAssertEqual(try context.fetch(FetchDescriptor<StoredRound>()).map(\.id), ["r1"])
        XCTAssertEqual(try context.fetch(FetchDescriptor<StoredRoutine>()).map(\.name), ["Wedges"])
        try StoredStar.toggle("r1", in: context)
        XCTAssertEqual(try context.fetch(FetchDescriptor<StoredStar>()).itemIDs, ["r1"])
    }
}
