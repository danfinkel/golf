import Foundation
import SwiftData
import TrackManKit

/// What "Copy as an AI prompt" writes about. A new page, such as a round,
/// adds a case and builds its own draft; the button and editor stay the same.
enum PromptSubject {
    case practiceShot(StoredShot)
    /// The shot at `index` of the hole's shots, in the order played.
    case holeShot(hole: Scorecard.Hole, index: Int, playedOn: Date)

    /// Finishes "Take this … to the AI app you use".
    var noun: String {
        switch self {
        case .practiceShot, .holeShot: return "shot"
        }
    }

    /// Writes the prompt from the saved data. Reads only.
    @MainActor
    func draft(in context: ModelContext) -> PromptDraft? {
        switch self {
        case .practiceShot(let shot):
            return ShotPrompt.practice(id: shot.id, shot: shot.record,
                                       others: Self.practice(club: shot.club, before: shot.date, except: shot.id, in: context))
        case .holeShot(let hole, let index, let playedOn):
            let shots = (hole.shots ?? []).sorted { ($0.shotNumber ?? 0) < ($1.shotNumber ?? 0) }
            guard shots.indices.contains(index) else { return nil }
            let others = shots[index].club.map { Self.practice(club: $0, before: playedOn, except: "", in: context) } ?? []
            return ShotPrompt.course(id: "hole\(hole.holeNumber ?? 0)#\(index)", hole: hole, index: index, others: others)
        }
    }

    /// Practice shots with a club over the coach's 90 days up to `date`, and
    /// the rest of that day, so an old shot is compared with how the golfer
    /// was hitting it then.
    @MainActor
    private static func practice(club: String, before date: Date, except id: String, in context: ModelContext) -> [ShotRecord] {
        let start = date.addingTimeInterval(-Double(CoachContext.baselineDays) * 24 * 3600)
        let end = date.addingTimeInterval(24 * 3600)
        let shots = (try? context.fetch(FetchDescriptor<StoredShot>(
            predicate: #Predicate { $0.club == club && $0.date >= start && $0.date <= end && $0.id != id }))) ?? []
        return shots.map(\.record)
    }
}
