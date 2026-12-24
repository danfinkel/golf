import Foundation

/// How the leaderboard ranks rounds.
public enum LeaderboardMetric: String, CaseIterable, Identifiable, Sendable {
    /// Strokes taken.
    case gross
    /// Strokes taken less handicap strokes.
    case net

    public var id: String { rawValue }
    public var title: String { self == .gross ? "Gross" : "Net" }
}

/// One round that could be on the leaderboard: yours or a friend's.
public struct LeaderboardRound: Sendable, Equatable {
    public let golferID: UUID
    /// The post's id for a friend's round, the stored round's id for yours.
    public let roundID: String
    public let playedAt: Date
    public let holes: Int
    public let gross: Int
    /// Nil when the golfer doesn't share it.
    public let net: Int?
    public let toPar: Int?

    /// Nil without a hole count and a score.
    public init?(golferID: UUID, roundID: String, playedAt: Date, holes: Int?, gross: Int?, net: Int?, toPar: Int?) {
        guard let holes, let gross, gross > 0 else { return nil }
        self.golferID = golferID
        self.roundID = roundID
        self.playedAt = playedAt
        self.holes = holes
        self.gross = gross
        self.net = net
        self.toPar = toPar
    }

    public func score(_ metric: LeaderboardMetric) -> Int? {
        metric == .gross ? gross : net
    }

    /// Gross or net against the par of the holes played.
    public func toPar(_ metric: LeaderboardMetric) -> Int? {
        guard let toPar, let score = score(metric) else { return nil }
        return toPar - gross + score
    }
}

/// A golfer's place on the leaderboard, with the round that earned it.
public struct LeaderboardStanding: Identifiable, Sendable, Equatable {
    public let rank: Int
    public let isTied: Bool
    public let score: Int
    public let round: LeaderboardRound

    public var id: UUID { round.golferID }
    /// "1", or "T2" for a shared place.
    public var place: String { isTied ? "T\(rank)" : "\(rank)" }
}

/// Each golfer's best round of the past 7 days. Nine and eighteen hole
/// rounds have separate boards, because their scores don't compare.
public enum WeeklyLeaderboard {
    public static let days = 7
    public static let holeCounts = [9, 18]

    public static func start(now: Date = Date()) -> Date {
        now.addingTimeInterval(-Double(days) * 86_400)
    }

    /// Lowest score first. Equal scores share a place.
    public static func standings(_ rounds: [LeaderboardRound], holes: Int, metric: LeaderboardMetric,
                                 now: Date = Date()) -> [LeaderboardStanding] {
        let best = bestRounds(rounds, holes: holes, metric: metric, now: now)
        let scores = best.compactMap { $0.score(metric) }
        return zip(best, scores).map { round, score in
            LeaderboardStanding(rank: scores.filter { $0 < score }.count + 1,
                                isTied: scores.filter { $0 == score }.count > 1,
                                score: score, round: round)
        }
    }

    /// The best gross round of each golfer who played this week but has no
    /// net score to rank.
    public static func withoutNet(_ rounds: [LeaderboardRound], holes: Int, now: Date = Date()) -> [LeaderboardRound] {
        let ranked = Set(bestRounds(rounds, holes: holes, metric: .net, now: now).map(\.golferID))
        return bestRounds(rounds, holes: holes, metric: .gross, now: now).filter { !ranked.contains($0.golferID) }
    }

    /// The board to open on: the one with more golfers this week, or
    /// eighteen holes when they're level.
    public static func usualHoles(_ rounds: [LeaderboardRound], now: Date = Date()) -> Int {
        func golfers(_ holes: Int) -> Int { bestRounds(rounds, holes: holes, metric: .gross, now: now).count }
        return golfers(9) > golfers(18) ? 9 : 18
    }

    private static func bestRounds(_ rounds: [LeaderboardRound], holes: Int, metric: LeaderboardMetric,
                                   now: Date) -> [LeaderboardRound] {
        let start = start(now: now)
        let eligible = rounds.filter {
            $0.holes == holes && $0.playedAt >= start && $0.playedAt <= now && $0.score(metric) != nil
        }
        // Lower score, then better against par, then the later round.
        func isBetter(_ a: LeaderboardRound, _ b: LeaderboardRound) -> Bool {
            let (scoreA, scoreB) = (a.score(metric) ?? .max, b.score(metric) ?? .max)
            if scoreA != scoreB { return scoreA < scoreB }
            let (parA, parB) = (a.toPar(metric) ?? .max, b.toPar(metric) ?? .max)
            if parA != parB { return parA < parB }
            if a.playedAt != b.playedAt { return a.playedAt > b.playedAt }
            return a.roundID < b.roundID
        }
        return Dictionary(grouping: eligible, by: \.golferID)
            .compactMap { $0.value.min(by: isBetter) }
            .sorted(by: isBetter)
    }
}
