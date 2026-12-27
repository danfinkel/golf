import Foundation
import SwiftData

/// A round or practice session the golfer starred. Kept apart from the synced
/// data, like `StoredTargetPractice`, so a full resync or signing out and
/// back in doesn't lose it. Stars stay on the phone: nothing shares them.
@Model
final class StoredStar {
    /// The `StoredRound` or `StoredActivity` id.
    @Attribute(.unique) var itemID: String
    var starredAt: Date

    init(itemID: String, starredAt: Date = Date()) {
        self.itemID = itemID
        self.starredAt = starredAt
    }

    static func find(_ itemID: String, in context: ModelContext) throws -> StoredStar? {
        try context.fetch(FetchDescriptor<StoredStar>(predicate: #Predicate { $0.itemID == itemID })).first
    }

    /// Stars the item, or takes its star off. Saved right away, so the same
    /// id can be starred again.
    static func toggle(_ itemID: String, in context: ModelContext) throws {
        if let star = try find(itemID, in: context) {
            context.delete(star)
        } else {
            context.insert(StoredStar(itemID: itemID))
        }
        try context.save()
    }

    /// Hands a star on when one item replaces another, like a synced round
    /// replacing its imported copy.
    static func move(from oldID: String, to newID: String, in context: ModelContext) throws {
        guard let star = try find(oldID, in: context) else { return }
        if try find(newID, in: context) == nil {
            context.insert(StoredStar(itemID: newID, starredAt: star.starredAt))
        }
        context.delete(star)
    }
}

extension Array where Element == StoredStar {
    var itemIDs: Set<String> { Set(map(\.itemID)) }
}
