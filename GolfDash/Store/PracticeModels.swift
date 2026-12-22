import Foundation
import SwiftData
import TrackManKit

/// A routine the golfer built: a name and an ordered list of drills, kept
/// as JSON so drills can gain fields without a schema change.
@Model
final class StoredRoutine {
    @Attribute(.unique) var id: UUID
    var name: String
    var createdAt: Date
    var drillsData: Data

    init(name: String, drills: [Drill]) {
        id = UUID()
        self.name = name
        createdAt = Date()
        drillsData = (try? JSONEncoder().encode(drills)) ?? Data()
    }

    var drills: [Drill] {
        get { (try? JSONDecoder().decode([Drill].self, from: drillsData)) ?? [] }
        set { drillsData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }
}

/// A drill the golfer made, kept so it can be added to other routines.
@Model
final class StoredDrill {
    @Attribute(.unique) var id: UUID
    var createdAt: Date
    var drillData: Data

    init(drill: Drill) {
        id = drill.id
        createdAt = Date()
        drillData = (try? JSONEncoder().encode(drill)) ?? Data()
    }

    var drill: Drill? {
        get { try? JSONDecoder().decode(Drill.self, from: drillData) }
        set { if let newValue { drillData = (try? JSONEncoder().encode(newValue)) ?? Data() } }
    }
}

/// One run of a routine: the session it was graded against, which drill
/// each shot went to, and the grade. The routine's drills are copied in, so
/// editing the routine later doesn't change past grades.
@Model
final class StoredRoutineRun {
    @Attribute(.unique) var id: UUID
    var routineID: UUID
    var routineName: String
    var activityID: String
    var sessionDate: Date
    var createdAt: Date
    var drillsData: Data
    /// Shot id -> drill index; -1 marks a shot taken out of every drill.
    /// Shots not listed use the automatic match.
    var overridesData: Data?
    /// Saved after each grade, so trends don't need to reload every session.
    var score: Double?
    var drillRatesData: Data?
    /// The coach's note as JSON, once written.
    var coachNoteData: Data?

    init(routine: StoredRoutine, activity: StoredActivity) {
        id = UUID()
        routineID = routine.id
        routineName = routine.name
        activityID = activity.id
        sessionDate = activity.date
        createdAt = Date()
        drillsData = routine.drillsData
    }

    var drills: [Drill] {
        (try? JSONDecoder().decode([Drill].self, from: drillsData)) ?? []
    }

    var overrides: [String: Int] {
        get { overridesData.flatMap { try? JSONDecoder().decode([String: Int].self, from: $0) } ?? [:] }
        set {
            if newValue.isEmpty {
                overridesData = nil
            } else {
                overridesData = try? JSONEncoder().encode(newValue)
            }
        }
    }

    var drillRates: [String: Double] {
        drillRatesData.flatMap { try? JSONDecoder().decode([String: Double].self, from: $0) } ?? [:]
    }

    var coachNote: CoachNote? {
        get { coachNoteData.flatMap { try? JSONDecoder().decode(CoachNote.self, from: $0) } }
        set { coachNoteData = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    /// Which drill each shot goes to: the automatic match, then the
    /// golfer's fixes on top.
    func assignment(for shots: [StoredShot]) -> [Int?] {
        let auto = DrillMatcher.match(drills: drills, clubs: shots.map(\.club))
        let fixes = overrides
        return zip(shots, auto).map { shot, matched in
            guard let fixed = fixes[shot.id] else { return matched }
            return fixed >= 0 ? fixed : nil
        }
    }

    func evaluate(shots: [StoredShot]) -> RoutineEvaluation {
        RoutineGrader.evaluate(drills: drills, shots: shots.map(\.record), assignment: assignment(for: shots))
    }

    /// Keeps the stored score in step with the latest grade.
    func record(_ evaluation: RoutineEvaluation) {
        score = evaluation.score
        var rates: [String: Double] = [:]
        for result in evaluation.drills {
            if let rate = result.hitRate { rates[result.drill.name] = rate }
        }
        drillRatesData = try? JSONEncoder().encode(rates)
    }

    var point: RoutineRunPoint? {
        score.map { RoutineRunPoint(id: id.uuidString, date: sessionDate, score: $0, drillRates: drillRates) }
    }
}

/// The coach's short note on a run.
struct CoachNote: Codable, Equatable {
    let headline: String
    let summary: String
    let tips: [String]
}

extension StoredShot {
    /// Position in its session, from the "<activity id>#<index>" id.
    var indexInSession: Int { Int(id.split(separator: "#").last ?? "") ?? 0 }
}

extension Array where Element == StoredShot {
    /// The order the shots were hit. TrackMan doesn't list a session's shots
    /// in order, so their times decide, then their place in its list.
    var inHitOrder: [StoredShot] {
        sorted { ($0.date, $0.indexInSession) < ($1.date, $1.indexInSession) }
    }
}
