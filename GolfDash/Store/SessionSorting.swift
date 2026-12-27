import Foundation
import SwiftData
import TrackManKit

/// The pin distances the golfer entered for one target practice session,
/// and what they said the session was. TrackMan saves neither. Kept apart
/// from the synced session, so signing out and back in doesn't lose them.
@Model
final class StoredTargetPractice {
    @Attribute(.unique) var activityID: String
    /// `SimulatorTheme` raw value, once the golfer picked one.
    var theme: String?
    /// `[TargetBlock]` as JSON; nil until the golfer edits the blocks.
    var blocksData: Data?

    init(activityID: String) {
        self.activityID = activityID
    }

    var blocks: [TargetBlock]? {
        get { blocksData.flatMap { try? JSONDecoder().decode([TargetBlock].self, from: $0) } }
        set { blocksData = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    /// This session's record, made if there isn't one yet.
    static func record(for activityID: String, in context: ModelContext) -> StoredTargetPractice {
        let known = try? context.fetch(FetchDescriptor<StoredTargetPractice>(
            predicate: #Predicate { $0.activityID == activityID })).first
        if let known { return known }
        let record = StoredTargetPractice(activityID: activityID)
        context.insert(record)
        return record
    }
}

extension StoredActivity {
    /// TrackMan calls it "Simulator", without saying which practice mode.
    var isSimulator: Bool { SimulatorTheme.isSimulator(typename: typename, kind: kind) }

    /// What the golfer said this simulator session was, else target
    /// practice once its shots are in and it isn't a round.
    var simulatorTheme: SimulatorTheme? {
        guard isSimulator, roundID == nil else { return nil }
        if let theme = theme.flatMap(SimulatorTheme.init(rawValue:)) { return theme }
        return shotsFetched ? .targetPractice : .other
    }

    /// The session's kind as shown everywhere, like "Virtual range" or
    /// "Target practice".
    var label: String { simulatorTheme?.label ?? Metrics.kindLabel(kind ?? typename) }
}

/// Sorts synced sessions into rounds and practice. TrackMan saves each
/// course round a second time as a "Simulator" session; those copies are
/// tied to their round here, so practice pages and stats leave them out.
@MainActor
enum SessionSorting {
    static func run(context: ModelContext) throws {
        let unsorted = try context.fetch(FetchDescriptor<StoredActivity>(
            predicate: #Predicate { $0.roundID == nil && $0.shotsFetched }))
            .filter(\.isSimulator)
        guard !unsorted.isEmpty else { return }

        let records = try context.fetch(FetchDescriptor<StoredTargetPractice>())
        let themes = Dictionary(records.map { ($0.activityID, $0.theme) }, uniquingKeysWith: { first, _ in first })
        // A session the golfer graded stays as practice: its grade needs the shots.
        let graded = Set(try context.fetch(FetchDescriptor<StoredRoutineRun>()).map(\.activityID))
        let allRounds = try context.fetch(FetchDescriptor<StoredRound>())
        var decoded: [String: RoundCopies.Round] = [:]

        for activity in unsorted {
            // Signing back in downloads the session again; put its theme back.
            if activity.theme == nil, let saved = themes[activity.id] ?? nil { activity.theme = saved }

            guard !graded.contains(activity.id) else { continue }
            let near = allRounds.filter { abs($0.date.timeIntervalSince(activity.date)) <= RoundCopies.window }
            guard !near.isEmpty else { continue }
            let rounds = near.map { round -> RoundCopies.Round in
                if let known = decoded[round.id] { return known }
                let carries = round.holes.flatMap { $0.shots ?? [] }.compactMap { $0.measurement?.carry }
                let result = RoundCopies.Round(id: round.id, date: round.date, carries: carries)
                decoded[round.id] = result
                return result
            }
            let id = activity.id
            let shots = try context.fetch(FetchDescriptor<StoredShot>(predicate: #Predicate { $0.activityID == id }))
            guard let roundID = RoundCopies.match(date: activity.date, carries: shots.compactMap(\.carry), rounds: rounds) else { continue }
            activity.roundID = roundID
            // Starred before its shots were in: the star belongs to the round.
            try StoredStar.move(from: id, to: roundID, in: context)
            // The round keeps these shots; this copy would count them as practice.
            for shot in shots { context.delete(shot) }
        }
        if context.hasChanges { try context.save() }
    }
}
