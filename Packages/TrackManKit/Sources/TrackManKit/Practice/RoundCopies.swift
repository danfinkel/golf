import Foundation

/// TrackMan saves every course round twice: as a scorecard, and as a
/// "Simulator" session holding the same shots. The copy would count round
/// shots, chips and putts included, as practice.
///
/// Nothing in the session names its round, but both carry the same
/// measurements to the last digit, so a session is matched by its carries.
public enum RoundCopies {
    /// A round's date and the carry of every shot TrackMan measured on it, in meters.
    public struct Round: Sendable, Equatable {
        public let id: String
        public let date: Date
        let carries: Set<Int>

        public init(id: String, date: Date, carries: [Double]) {
            self.id = id
            self.date = date
            self.carries = Set(carries.compactMap(RoundCopies.key))
        }
    }

    /// A round and its copy start within the time it takes to play.
    public static let window: TimeInterval = 24 * 3600

    /// The round this session is a copy of, or nil when it's practice. At
    /// least half the session's measured shots must be in the round, so a
    /// round the golfer didn't finish recording still matches.
    public static func match(date: Date, carries: [Double], rounds: [Round]) -> String? {
        let keys = carries.compactMap(key)
        guard !keys.isEmpty else { return nil }
        let best = rounds
            .filter { abs($0.date.timeIntervalSince(date)) <= window }
            .map { round in (id: round.id, hits: keys.filter(round.carries.contains).count) }
            .max { $0.hits < $1.hits }
        guard let best, best.hits > 0, best.hits * 2 >= keys.count else { return nil }
        return best.id
    }

    /// Carry to a tenth of a millimeter: exact for a copy, and never equal
    /// by chance for two different shots.
    private static func key(_ meters: Double) -> Int? {
        guard meters.isFinite, abs(meters) < 10_000 else { return nil }
        return Int((meters * 10_000).rounded())
    }
}
