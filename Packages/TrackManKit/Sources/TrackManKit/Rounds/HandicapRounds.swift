import Foundation

/// Which rounds count toward the current handicap.
///
/// TrackMan averages the best 8 score differentials of the latest 20
/// eligible rounds, and flags the ones it used (`isInAvg`). Every eligible
/// round gets a handicap update, so having an update is not enough: the
/// update has to be in the average too. The flags change as rounds are added.
/// https://support.trackmangolf.com/hc/en-us/articles/8997401142427
///
/// TrackMan's handicap history doesn't say which scorecard each update came
/// from, only when it was made. An update is written when an eligible round
/// is finished, so each update is paired with the latest round that started
/// before it, within `window`. A round with no update wasn't eligible.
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
        /// Whether the handicap average uses this update now; nil when unknown.
        public let isInAverage: Bool?
        public init(id: String, date: Date, scoreDifferential: Double? = nil, isInAverage: Bool?) {
            self.id = id
            self.date = date
            self.scoreDifferential = scoreDifferential
            self.isInAverage = isInAverage
        }
    }

    /// Whether a round counts, and how it rated if it does.
    public enum Status: Sendable, Equatable {
        case counted(scoreDifferential: Double?)
        case notCounted
    }

    /// Round id to status. Empty when there is no handicap history at all,
    /// since then nothing can be said either way. Rounds played before the
    /// first update are left out too: the history may not reach back that far.
    /// So are rounds whose update doesn't say whether it's in the average.
    public static func statuses(rounds: [Round], updates: [Update], window: TimeInterval = window) -> [String: Status] {
        // Handicaps from a player's own file never say what they average.
        guard updates.contains(where: { $0.isInAverage != nil }),
              let firstUpdate = updates.map(\.date).min() else { return [:] }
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
                guard let isInAverage = update.isInAverage else { continue }
                result[round.id] = isInAverage ? .counted(scoreDifferential: update.scoreDifferential) : .notCounted
            } else if round.date >= firstUpdate.addingTimeInterval(-window) {
                result[round.id] = .notCounted
            }
        }
        return result
    }
}
