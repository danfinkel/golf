import Foundation

// Compete: one golfer's finished round is the target, and friends play the
// same holes before a deadline to beat it. Both rounds stay as they were
// entered; everything here is worked out from them.

/// Which holes a challenge is over. Front and back nines don't compare, so
/// they don't match each other.
public enum ChallengeHoles: String, Codable, Sendable, Equatable {
    case front, back
    /// Nine holes, without knowing which: a round typed in as a total.
    case nine
    case eighteen

    public var count: Int { self == .eighteen ? 18 : 9 }

    public var title: String {
        switch self {
        case .front: return "Front 9"
        case .back: return "Back 9"
        case .nine: return "9 holes"
        case .eighteen: return "18 holes"
        }
    }

    /// Nil unless the round is a whole nine or eighteen.
    public init?(holesPlayed: Int?, numbers: [Int]) {
        switch holesPlayed {
        case 18: self = .eighteen
        case 9:
            if numbers.count == 9, Set(numbers) == Set(1...9) { self = .front }
            else if numbers.count == 9, Set(numbers) == Set(10...18) { self = .back }
            else { self = .nine }
        default: return nil
        }
    }
}

/// A round as a challenge keeps it: a copy, so a deleted post can't change a
/// result.
public struct ChallengeEntry: Codable, Sendable, Equatable {
    public struct Hole: Codable, Sendable, Equatable {
        public var number: Int
        public var par: Int?
        public var score: Int?
        /// Stroke index, which says where handicap strokes fall.
        public var index: Int?

        public init(number: Int, par: Int?, score: Int?, index: Int? = nil) {
            self.number = number
            self.par = par
            self.score = score
            self.index = index
        }
    }

    /// Where the score came from. Anyone can see a typed-in one is.
    public enum Source: String, Codable, Sendable { case trackman, file, typed }

    /// Left out by the server, except to the phone that sent it.
    public var sourceID: String?
    public var playedAt: Date
    public var course: String?
    public var tee: String?
    public var gross: Int
    public var net: Int?
    public var courseHandicap: Double?
    public var toPar: Int?
    public var source: Source?
    public var holes: [Hole]?

    public enum CodingKeys: String, CodingKey {
        case course, tee, gross, net, source, holes
        case sourceID = "source_id"
        case playedAt = "played_at"
        case courseHandicap = "course_handicap"
        case toPar = "to_par"
    }

    public init(sourceID: String? = nil, playedAt: Date, course: String? = nil, tee: String? = nil, gross: Int, net: Int? = nil,
                courseHandicap: Double? = nil, toPar: Int? = nil, source: Source? = nil, holes: [Hole]? = nil) {
        self.sourceID = sourceID
        self.playedAt = playedAt
        self.course = course
        self.tee = tee
        self.gross = gross
        self.net = net
        self.courseHandicap = courseHandicap
        self.toPar = toPar
        self.source = source
        self.holes = holes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sourceID = try c.decodeIfPresent(String.self, forKey: .sourceID)
        playedAt = try c.decode(Date.self, forKey: .playedAt)
        course = try c.decodeIfPresent(String.self, forKey: .course)
        tee = try c.decodeIfPresent(String.self, forKey: .tee)
        gross = try c.decode(Int.self, forKey: .gross)
        net = try c.decodeIfPresent(Int.self, forKey: .net)
        courseHandicap = try c.decodeIfPresent(Double.self, forKey: .courseHandicap)
        toPar = try c.decodeIfPresent(Int.self, forKey: .toPar)
        source = try? c.decodeIfPresent(Source.self, forKey: .source)
        holes = try? c.decodeIfPresent([Hole].self, forKey: .holes)
    }

    /// Strokes the handicap took off.
    public var strokes: Int? { net.map { gross - $0 } }

    /// Net against par, which compares across courses: the course handicap
    /// already allows for how hard each one is.
    public var netToPar: Int? {
        guard let net, let toPar else { return nil }
        return toPar - gross + net
    }
}

public enum ChallengeMetric: String, Codable, Sendable { case net, gross }

public struct ChallengePlayer: Decodable, Sendable, Equatable, Identifiable {
    public enum Status: String, Decodable, Sendable { case invited, accepted, declined }

    public let id: UUID
    public let username: String
    public let displayName: String
    public var status: Status
    public var acceptedAt: Date?
    public var entry: ChallengeEntry?
    /// How many rounds they've taken out as the wrong one.
    public var removedCount: Int
    /// Those rounds' ids; yours only.
    public var removed: [String]

    enum CodingKeys: String, CodingKey {
        case id, username, status, entry, removed
        case displayName = "display_name"
        case acceptedAt = "accepted_at"
        case removedCount = "removed_count"
    }

    public init(id: UUID, username: String, displayName: String, status: Status, acceptedAt: Date? = nil,
                entry: ChallengeEntry? = nil, removedCount: Int = 0, removed: [String] = []) {
        self.id = id
        self.username = username
        self.displayName = displayName
        self.status = status
        self.acceptedAt = acceptedAt
        self.entry = entry
        self.removedCount = removedCount
        self.removed = removed
    }

    /// "Dan" for "Dan Finkel", to fit a sentence.
    public var firstName: String { displayName.split(separator: " ").first.map(String.init) ?? displayName }
}

public struct Challenge: Decodable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let creatorID: UUID
    /// Whose round everyone is trying to beat.
    public let targetID: UUID
    /// Nil when any course counts.
    public let course: String?
    public let holes: ChallengeHoles
    public var metric: ChallengeMetric
    public let message: String?
    public let createdAt: Date
    public let endsAt: Date
    public var players: [ChallengePlayer]

    enum CodingKeys: String, CodingKey {
        case id, course, holes, metric, message, players
        case creatorID = "creator_id"
        case targetID = "target_id"
        case createdAt = "created_at"
        case endsAt = "ends_at"
    }

    public init(id: UUID, creatorID: UUID, targetID: UUID, course: String?, holes: ChallengeHoles, metric: ChallengeMetric,
                message: String? = nil, createdAt: Date, endsAt: Date, players: [ChallengePlayer]) {
        self.id = id
        self.creatorID = creatorID
        self.targetID = targetID
        self.course = course
        self.holes = holes
        self.metric = metric
        self.message = message
        self.createdAt = createdAt
        self.endsAt = endsAt
        self.players = players
    }

    /// Rounds played in time can still sync for a day after the deadline.
    public static let grace: TimeInterval = 86_400

    public func player(_ id: UUID) -> ChallengePlayer? { players.first { $0.id == id } }
    public var target: ChallengePlayer? { player(targetID) }

    /// The number that decides it: lower wins. Strokes on one course; net
    /// against par when any course counts.
    public func score(_ entry: ChallengeEntry) -> Int? {
        if course == nil { return entry.netToPar }
        return metric == .net ? entry.net : entry.gross
    }

    /// "33", or "−2" when any course counts.
    public func scoreLabel(_ entry: ChallengeEntry) -> String? {
        score(entry).map { course == nil ? RoundMetrics.toParLabel($0) : "\($0)" }
    }

    /// Everyone who could play has, or time is up.
    public func isOver(now: Date = Date()) -> Bool {
        if now > endsAt.addingTimeInterval(Self.grace) { return true }
        let chasing = players.filter { $0.id != targetID && $0.status != .declined }
        return chasing.allSatisfy { $0.entry != nil || ($0.status == .invited && now > endsAt) }
    }

    // MARK: Standings

    public struct Standing: Sendable, Equatable, Identifiable {
        public let player: ChallengePlayer
        /// Nil until they've played. "1", or "T2" for a shared place.
        public let place: String?
        public var id: UUID { player.id }
    }

    /// Best score first, then those still to play, then those who can't.
    public var standings: [Standing] {
        let played = players.compactMap { player in player.entry.flatMap(score).map { (player: player, score: $0) } }
            .sorted { $0.score != $1.score ? $0.score < $1.score : $0.player.username < $1.player.username }
        let done = Set(played.map(\.player.id))
        let order: [ChallengePlayer.Status] = [.accepted, .invited, .declined]
        let waiting = players.filter { !done.contains($0.id) }.sorted {
            let (a, b) = (order.firstIndex(of: $0.status) ?? 0, order.firstIndex(of: $1.status) ?? 0)
            return a != b ? a < b : $0.username < $1.username
        }
        return played.map { entry in
            let rank = played.filter { $0.score < entry.score }.count + 1
            let tied = played.filter { $0.score == entry.score }.count > 1
            return Standing(player: entry.player, place: tied ? "T\(rank)" : "\(rank)")
        } + waiting.map { Standing(player: $0, place: nil) }
    }

    // MARK: Head to head

    public enum Outcome: Sendable, Equatable {
        case won(by: Int), lost(by: Int), halved
    }

    /// How `me` did against `other`; nil until both have played.
    public func outcome(for me: UUID, against other: UUID) -> Outcome? {
        guard let mine = player(me)?.entry.flatMap(score), let theirs = player(other)?.entry.flatMap(score) else { return nil }
        if mine == theirs { return .halved }
        return mine < theirs ? .won(by: theirs - mine) : .lost(by: mine - theirs)
    }

    // MARK: The number to beat

    public struct Goal: Sendable, Equatable {
        /// The highest score that wins: strokes, or net against par when any
        /// course counts.
        public let winning: Int
        /// Handicap strokes you get, when the goal allows for them.
        public let strokes: Int?
        public var halving: Int { winning + 1 }
    }

    /// What a golfer has to shoot. On net it's turned back into strokes they
    /// will actually count, given what their handicap usually takes off over
    /// this many holes; without that it stays a net score.
    public func goal(strokes: Int?) -> Goal? {
        guard let target = target?.entry.flatMap(score) else { return nil }
        guard course != nil, metric == .net, let strokes else { return Goal(winning: target - 1, strokes: nil) }
        return Goal(winning: target + strokes - 1, strokes: strokes)
    }

    /// The target's worst holes, where there are shots to gain.
    public var slips: [ChallengeEntry.Hole] {
        guard course != nil else { return [] }
        func over(_ hole: ChallengeEntry.Hole) -> Int { (hole.score ?? 0) - (hole.par ?? 0) }
        return Array((target?.entry?.holes ?? [])
            .filter { $0.par != nil && $0.score != nil && over($0) > 0 }
            .sorted { over($0) != over($1) ? over($0) > over($1) : $0.number < $1.number }
            .prefix(2))
    }
}

/// Wins between you and each friend, over every challenge you've both played.
public struct Rivalry: Sendable, Equatable, Identifiable {
    public let opponent: ChallengePlayer
    public var wins = 0
    public var losses = 0
    public var halves = 0
    public var id: UUID { opponent.id }

    /// "You lead 4–1", "Sam leads 3–2", "All square 2–2".
    public var label: String {
        if wins == losses { return "All square \(wins)–\(losses)" }
        return wins > losses ? "You lead \(wins)–\(losses)" : "\(opponent.firstName) leads \(losses)–\(wins)"
    }

    /// The friends you've played most come first.
    public static func all(for me: UUID, in challenges: [Challenge]) -> [Rivalry] {
        var found: [UUID: Rivalry] = [:]
        for challenge in challenges {
            for player in challenge.players where player.id != me {
                guard let outcome = challenge.outcome(for: me, against: player.id) else { continue }
                var rivalry = found[player.id] ?? Rivalry(opponent: player)
                switch outcome {
                case .won: rivalry.wins += 1
                case .lost: rivalry.losses += 1
                case .halved: rivalry.halves += 1
                }
                found[player.id] = rivalry
            }
        }
        return found.values.sorted {
            let (a, b) = ($0.wins + $0.losses + $0.halves, $1.wins + $1.losses + $1.halves)
            return a != b ? a > b : $0.opponent.username < $1.opponent.username
        }
    }
}
