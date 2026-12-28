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
/// from, only a time. That time is near the round's start but can fall on
/// either side of it: after the next round has started, or before its own
/// round did. So the clock only narrows the choice. Updates are matched to
/// rounds in order, by which round's score best explains the update's
/// differential and then by time. A round with no update wasn't eligible.
public enum HandicapRounds {
    /// Rounds can run long and TrackMan can post the update a while after
    /// the last putt; more than this apart and they aren't the same round.
    public static let window: TimeInterval = 36 * 60 * 60
    /// How long before its round's start an update can be dated.
    static let earlyWindow: TimeInterval = 12 * 60 * 60

    public struct Round: Sendable, Equatable {
        public let id: String
        public let date: Date
        /// The score to par and TrackMan's 18-hole course handicap, used to
        /// estimate the round's differential.
        public let toPar: Int?
        public let holesPlayed: Int?
        public let courseHandicap: Double?
        public init(id: String, date: Date, toPar: Int? = nil, holesPlayed: Int? = nil, courseHandicap: Double? = nil) {
            self.id = id
            self.date = date
            self.toPar = toPar
            self.holesPlayed = holesPlayed
            self.courseHandicap = courseHandicap
        }

        /// Roughly the differential this round should have for a golfer of
        /// handicap `index`. The course handicap holds the course rating
        /// (index x slope / 113 + rating - par), so only the slope is a guess.
        func estimatedDifferential(index: Double) -> Double? {
            guard let toPar, let holesPlayed, holesPlayed > 0, let courseHandicap else { return nil }
            let toParOver18 = Double(toPar) * 18 / Double(holesPlayed)
            return index + (toParOver18 - courseHandicap) * 113 / HandicapRounds.typicalSlope
        }
    }

    public struct Update: Sendable, Equatable {
        public let id: String
        public let date: Date
        public let scoreDifferential: Double?
        /// Whether the handicap average uses this update now; nil when unknown.
        public let isInAverage: Bool?
        /// The handicap before this update.
        public let previousHandicap: Double?
        public init(id: String, date: Date, scoreDifferential: Double? = nil, isInAverage: Bool?, previousHandicap: Double? = nil) {
            self.id = id
            self.date = date
            self.scoreDifferential = scoreDifferential
            self.isInAverage = isInAverage
            self.previousHandicap = previousHandicap
        }
    }

    /// Whether a round counts, and how it rated. A round that wasn't
    /// eligible has no differential.
    public enum Status: Sendable, Equatable {
        case counted(scoreDifferential: Double?)
        case notCounted(scoreDifferential: Double?)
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
        // Every rated round has a differential, so an entry without one isn't a round's.
        let rated = updates.filter { $0.scoreDifferential != nil }
        let matched = match(rounds: sortedRounds, updates: (rated.isEmpty ? updates : rated).sorted { $0.date < $1.date }, window: window)
        var result: [String: Status] = [:]
        for round in sortedRounds {
            if let update = matched[round.id] {
                guard let isInAverage = update.isInAverage else { continue }
                result[round.id] = isInAverage ? .counted(scoreDifferential: update.scoreDifferential) : .notCounted(scoreDifferential: update.scoreDifferential)
            } else if round.date >= firstUpdate.addingTimeInterval(-window) {
                result[round.id] = .notCounted(scoreDifferential: nil)
            }
        }
        return result
    }

    // MARK: Matching

    static let typicalSlope = 125.0
    /// Leaving an update without a round costs more than any likely match,
    /// but less than pushing several updates onto the wrong rounds.
    private static let unmatchedCost = 16.0
    /// Differentials further apart than this are equally unlikely; blow-up
    /// holes are capped in the real one, so estimates of bad rounds run high.
    private static let maxDifferentialGap = 10.0
    /// How many strokes of disagreement an hour between the start and the
    /// update is worth: with no scores to go on, the nearest round wins.
    private static let costPerHour = 0.5
    /// The same for an update dated before the start at all.
    private static let earlyCost = 1.0

    /// How badly an update fits a round; nil when it can't be from it.
    private static func cost(of round: Round, _ update: Update, window: TimeInterval) -> Double? {
        let elapsed = update.date.timeIntervalSince(round.date)
        guard elapsed >= -earlyWindow, elapsed <= window else { return nil }
        var gap = 0.0
        if let differential = update.scoreDifferential, let index = update.previousHandicap,
           let estimate = round.estimatedDifferential(index: index) {
            gap = min(abs(estimate - differential), maxDifferentialGap)
        }
        return gap + abs(elapsed) / 3600 * costPerHour + (elapsed < 0 ? earlyCost : 0)
    }

    /// Round id to update: the cheapest way to pair the two lists, both
    /// oldest first, without any pairs crossing.
    private static func match(rounds: [Round], updates: [Update], window: TimeInterval) -> [String: Update] {
        enum Step { case skipRound, skipUpdate, pair }
        let width = rounds.count + 1
        var steps = [Step](repeating: .skipRound, count: (updates.count + 1) * width)
        // The cost of the best pairing of the updates so far with the first n rounds.
        var costs = [Double](repeating: 0, count: width)
        for (row, update) in updates.enumerated() {
            var next = [Double](repeating: 0, count: width)
            next[0] = costs[0] + unmatchedCost
            steps[(row + 1) * width] = .skipUpdate
            for (column, round) in rounds.enumerated() {
                var best = next[column]
                var step = Step.skipRound
                if costs[column + 1] + unmatchedCost < best {
                    best = costs[column + 1] + unmatchedCost
                    step = .skipUpdate
                }
                if let fit = cost(of: round, update, window: window), costs[column] + fit < best {
                    best = costs[column] + fit
                    step = .pair
                }
                next[column + 1] = best
                steps[(row + 1) * width + column + 1] = step
            }
            costs = next
        }
        var matched: [String: Update] = [:]
        var row = updates.count, column = rounds.count
        while row > 0 {
            switch steps[row * width + column] {
            case .skipRound: column -= 1
            case .skipUpdate: row -= 1
            case .pair:
                matched[rounds[column - 1].id] = updates[row - 1]
                row -= 1
                column -= 1
            }
        }
        return matched
    }
}
