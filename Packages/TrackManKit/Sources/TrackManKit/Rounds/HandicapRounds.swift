import Foundation

/// Which rounds counted toward the handicap.
///
/// TrackMan's handicap history doesn't say which scorecard each update came
/// from, only when it was made. An update is written when a counting round
/// is finished, so each update is paired with the latest round that started
/// before it, within `window`. A round paired with an update counted; any
/// other round didn't.
public enum HandicapRounds {
    /// Rounds can run long and TrackMan can post the update a while after
    /// the last putt; more than this apart and they aren't the same round.
    public static let window: TimeInterval = 36 * 60 * 60

    public struct Round: Sendable, Equatable {
        public let id: String
        public let date: Date
        public init(id: String, date: Date) {
            self.id = id
            self.date = date
        }
    }

    public struct Update: Sendable, Equatable {
        public let id: String
        public let date: Date
        public let scoreDifferential: Double?
        public init(id: String, date: Date, scoreDifferential: Double? = nil) {
            self.id = id
            self.date = date
            self.scoreDifferential = scoreDifferential
        }
    }

    /// Whether a round counted, and how it rated if it did.
    public enum Status: Sendable, Equatable {
        case counted(scoreDifferential: Double?)
        case notCounted
    }

    /// Round id to status. Empty when there is no handicap history at all,
    /// since then nothing can be said either way. Rounds played before the
    /// first update are left out too: the history may not reach back that far.
    public static func statuses(rounds: [Round], updates: [Update], window: TimeInterval = window) -> [String: Status] {
        guard let firstUpdate = updates.map(\.date).min() else { return [:] }
        let sortedRounds = rounds.sorted { $0.date < $1.date }
        var matched: [String: Update] = [:]
        // Oldest update first, each taking the latest round before it that
        // no update has taken yet.
        for update in updates.sorted(by: { $0.date < $1.date }) {
            let candidate = sortedRounds.last { round in
                round.date <= update.date
                    && update.date.timeIntervalSince(round.date) <= window
                    && matched[round.id] == nil
            }
            if let candidate { matched[candidate.id] = update }
        }
        var result: [String: Status] = [:]
        for round in sortedRounds {
            if let update = matched[round.id] {
                result[round.id] = .counted(scoreDifferential: update.scoreDifferential)
            } else if round.date >= firstUpdate.addingTimeInterval(-window) {
                result[round.id] = .notCounted
            }
        }
        return result
    }
}
