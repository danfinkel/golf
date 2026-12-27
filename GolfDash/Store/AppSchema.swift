import Foundation
import SwiftData

/// The on-device store's schema, frozen as version 1 for the first public
/// release. Synced TrackMan data can always be downloaded again, but
/// routines and graded runs live only on the phone, so a model change must
/// never leave the store unopenable.
///
/// To change a model later:
/// 1. Copy each model class you're changing, as it is today, into every
///    schema version that uses it, as a nested type, so those versions keep
///    describing the store as shipped.
/// 2. Make the change on the top-level class and list the models in a new
///    schema version. Use it in `LocalStore.makeContainer`.
/// 3. Add it to `AppMigrationPlan.schemas` with a stage from the version
///    before: `.lightweight` for added optional or defaulted properties,
///    `.custom` when values must be rewritten.
/// 4. Extend `GolfDashTests/MigrationTests.swift`.
enum AppSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [StoredRound.self, StoredActivity.self, StoredShot.self, StoredHandicap.self,
         StoredRoutine.self, StoredDrill.self, StoredRoutineRun.self]
    }

    /// The handicap entry as version 1 stored it.
    @Model
    final class StoredHandicap {
        @Attribute(.unique) var id: String
        var date: Date
        var value: Double
        var previous: Double?
        var scoreDifferential: Double?

        init(id: String, date: Date, value: Double) {
            self.id = id
            self.date = date
            self.value = value
        }
    }

    /// The practice session as versions 1 and 2 stored it.
    @Model
    final class StoredActivity {
        @Attribute(.unique) var id: String
        var typename: String
        var kind: String?
        var date: Date
        var strokeCount: Int?
        var shotsFetched: Bool = false
        var shotFieldsVersion: Int = 0
        var sharedPostID: String?

        init(id: String, typename: String, date: Date) {
            self.id = id
            self.typename = typename
            self.date = date
        }
    }
}

/// Version 2 adds `StoredHandicap.isInAverage`.
enum AppSchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)

    static var models: [any PersistentModel.Type] {
        [StoredRound.self, AppSchemaV1.StoredActivity.self, StoredShot.self, StoredHandicap.self,
         StoredRoutine.self, StoredDrill.self, StoredRoutineRun.self]
    }
}

/// Version 3 adds `StoredActivity.roundID` and `theme`, and pin distances
/// for target practice.
enum AppSchemaV3: VersionedSchema {
    static let versionIdentifier = Schema.Version(3, 0, 0)

    static var models: [any PersistentModel.Type] {
        [StoredRound.self, StoredActivity.self, StoredShot.self, StoredHandicap.self,
         StoredRoutine.self, StoredDrill.self, StoredRoutineRun.self, StoredTargetPractice.self]
    }
}

/// Version 4 adds stars on rounds and practice sessions.
enum AppSchemaV4: VersionedSchema {
    static let versionIdentifier = Schema.Version(4, 0, 0)

    static var models: [any PersistentModel.Type] {
        AppSchemaV3.models + [StoredStar.self]
    }
}

enum AppMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [AppSchemaV1.self, AppSchemaV2.self, AppSchemaV3.self, AppSchemaV4.self] }
    static var stages: [MigrationStage] {
        [.lightweight(fromVersion: AppSchemaV1.self, toVersion: AppSchemaV2.self),
         .lightweight(fromVersion: AppSchemaV2.self, toVersion: AppSchemaV3.self),
         .lightweight(fromVersion: AppSchemaV3.self, toVersion: AppSchemaV4.self)]
    }
}

enum LocalStore {
    /// The app's store, opened through the migration plan. If it can't be
    /// opened, the app still launches on an in-memory store for this run
    /// rather than crash or delete the file, so an update that fixes the
    /// migration can still read everything that was saved.
    static func makeContainer() -> ModelContainer {
        let schema = Schema(versionedSchema: AppSchemaV4.self)
        do {
            return try ModelContainer(for: schema, migrationPlan: AppMigrationPlan.self,
                                      configurations: ModelConfiguration(schema: schema))
        } catch {
            print("Couldn't open the saved data, using a temporary store: \(error)")
            let memory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            // An in-memory store of a valid schema always opens.
            return try! ModelContainer(for: schema, configurations: memory)
        }
    }
}
