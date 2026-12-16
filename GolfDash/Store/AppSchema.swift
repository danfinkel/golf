import Foundation
import SwiftData

/// The on-device store's schema, frozen as version 1 for the first public
/// release. Synced TrackMan data can always be downloaded again, but
/// routines and graded runs live only on the phone, so a model change must
/// never leave the store unopenable.
///
/// To change a model later:
/// 1. Copy today's model classes, unchanged, into `AppSchemaV1` as nested
///    types, so version 1 keeps describing the store as shipped.
/// 2. Make the change on the top-level classes and list them in a new
///    `AppSchemaV2` with version 2.0.0.
/// 3. Add V2 to `AppMigrationPlan.schemas` and a stage from V1 to V2:
///    `.lightweight` for added optional or defaulted properties, `.custom`
///    when values must be rewritten.
enum AppSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [StoredRound.self, StoredActivity.self, StoredShot.self, StoredHandicap.self,
         StoredRoutine.self, StoredDrill.self, StoredRoutineRun.self]
    }
}

enum AppMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [AppSchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

enum LocalStore {
    /// The app's store, opened through the migration plan. If it can't be
    /// opened, the app still launches on an in-memory store for this run
    /// rather than crash or delete the file, so an update that fixes the
    /// migration can still read everything that was saved.
    static func makeContainer() -> ModelContainer {
        let schema = Schema(versionedSchema: AppSchemaV1.self)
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
