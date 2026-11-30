import CryptoKit
import Foundation

// What a shared round or practice session looks like on the social feed.
// Everything here is a SUMMARY built on the phone: individual shots, shot
// positions and TrackMan ids never leave the device. Distances stay in
// meters and speeds in m/s, as TrackMan returns them; each reader's app
// converts to its own units.

public enum PostKind: String, Codable, Sendable, Equatable {
    case round, practice
}

public enum PostVisibility: String, Codable, Sendable, Equatable, CaseIterable {
    case onlyMe = "only_me"
    case followers
    case everyone
}

/// Choices the player makes about what a round post reveals.
public struct SharingOptions: Sendable, Equatable {
    /// Net score and course handicap reveal the handicap, so they are sent
    /// only when the player turns on "Show your handicap".
    public var includeHandicap: Bool
    /// Par, score and putts for each hole, for a scorecard view.
    public var includeHoles: Bool

    public init(includeHandicap: Bool = false, includeHoles: Bool = true) {
        self.includeHandicap = includeHandicap
        self.includeHoles = includeHoles
    }
}

/// The round facts the app already stores, independent of SwiftData.
public struct RoundFacts: Sendable, Equatable {
    public var id: String
    public var date: Date
    public var isCompleted: Bool
    public var courseName: String?
    public var teeName: String?
    public var holesPlayed: Int?
    public var grossScore: Int?
    public var toPar: Int?
    public var netScore: Int?
    public var courseHandicap: Double?
    public var outScore: Int?
    public var inScore: Int?
    public var fairwaysHit: Int?
    public var fairwaysLeft: Int?
    public var fairwaysRight: Int?
    public var greensInRegulation: Int?
    public var putts: Int?
    public var eagles: Int?
    public var birdies: Int?
    public var pars: Int?
    public var bogeys: Int?
    public var doubleBogeys: Int?
    public var triplesOrWorse: Int?
    public var driveAverageMeters: Double?
    public var driveMaxMeters: Double?
    public var holes: [Scorecard.Hole]

    public init(id: String, date: Date, isCompleted: Bool = false, courseName: String? = nil, teeName: String? = nil,
                holesPlayed: Int? = nil, grossScore: Int? = nil, toPar: Int? = nil, netScore: Int? = nil,
                courseHandicap: Double? = nil, outScore: Int? = nil, inScore: Int? = nil,
                fairwaysHit: Int? = nil, fairwaysLeft: Int? = nil, fairwaysRight: Int? = nil,
                greensInRegulation: Int? = nil, putts: Int? = nil, eagles: Int? = nil, birdies: Int? = nil,
                pars: Int? = nil, bogeys: Int? = nil, doubleBogeys: Int? = nil, triplesOrWorse: Int? = nil,
                driveAverageMeters: Double? = nil, driveMaxMeters: Double? = nil, holes: [Scorecard.Hole] = []) {
        self.id = id
        self.date = date
        self.isCompleted = isCompleted
        self.courseName = courseName
        self.teeName = teeName
        self.holesPlayed = holesPlayed
        self.grossScore = grossScore
        self.toPar = toPar
        self.netScore = netScore
        self.courseHandicap = courseHandicap
        self.outScore = outScore
        self.inScore = inScore
        self.fairwaysHit = fairwaysHit
        self.fairwaysLeft = fairwaysLeft
        self.fairwaysRight = fairwaysRight
        self.greensInRegulation = greensInRegulation
        self.putts = putts
        self.eagles = eagles
        self.birdies = birdies
        self.pars = pars
        self.bogeys = bogeys
        self.doubleBogeys = doubleBogeys
        self.triplesOrWorse = triplesOrWorse
        self.driveAverageMeters = driveAverageMeters
        self.driveMaxMeters = driveMaxMeters
        self.holes = holes
    }
}

/// The card for a shared round. Stored as the post's `summary` JSON.
public struct RoundSummary: Codable, Sendable, Equatable {
    public static let version = 1

    public struct Fairways: Codable, Sendable, Equatable {
        public var hit: Int?
        public var left: Int?
        public var right: Int?
    }

    public struct Scoring: Codable, Sendable, Equatable {
        public var eagles: Int?
        public var birdies: Int?
        public var pars: Int?
        public var bogeys: Int?
        public var doubles: Int?
        public var triplesPlus: Int?
    }

    public struct Hole: Codable, Sendable, Equatable {
        public var number: Int
        public var par: Int?
        public var score: Int?
        public var putts: Int?
    }

    public var course: String?
    public var tee: String?
    public var holesPlayed: Int?
    public var par: Int?
    public var gross: Int?
    public var toPar: Int?
    public var outScore: Int?
    public var inScore: Int?
    public var net: Int?
    public var courseHandicap: Double?
    public var fairways: Fairways?
    public var gir: Int?
    public var putts: Int?
    public var scoring: Scoring?
    public var driveAvgM: Double?
    public var driveMaxM: Double?
    public var holes: [Hole]?
}

/// The card for a shared practice session.
public struct PracticeSummary: Codable, Sendable, Equatable {
    public static let version = 1

    public struct Club: Codable, Sendable, Equatable {
        public var club: String
        public var shots: Int
        public var avgCarryM: Double?
        public var avgBallSpeedMps: Double?
        public var avgSmash: Double?
    }

    public var sessionKind: String?
    public var shots: Int
    public var topBallSpeedMps: Double?
    /// Longest average carry first.
    public var clubs: [Club]
}

/// A row for the `posts` table, ready to upsert on (owner_id, source, source_id).
public struct NewPost<Summary: Codable & Sendable & Equatable>: Encodable, Sendable, Equatable {
    public var ownerId: UUID?
    public var kind: PostKind
    public var source: String
    public var sourceId: String
    public var playedAt: Date
    public var visibility: PostVisibility
    public var caption: String?
    public var courseName: String?
    public var holesPlayed: Int?
    public var grossScore: Int?
    public var toPar: Int?
    public var shotCount: Int?
    public var summary: Summary
    public var summaryVersion: Int
}

public enum PostSummaries {
    public static let source = "trackman"

    /// A stable, one-way id for a TrackMan round or session, so sharing it
    /// again updates the same post without uploading TrackMan's own id.
    public static func sourceID(forTrackManID id: String) -> String {
        SHA256.hash(data: Data("trackman:\(id)".utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// The summary for a finished round, or nil when the round is unfinished.
    public static func round(_ round: RoundFacts, options: SharingOptions = .init()) -> RoundSummary? {
        guard RoundMetrics.isFinished(isCompleted: round.isCompleted, holesPlayed: round.holesPlayed) else { return nil }
        let sortedHoles = round.holes
            .filter { $0.holeNumber != nil }
            .sorted { ($0.holeNumber ?? 0) < ($1.holeNumber ?? 0) }
        let fairways = RoundSummary.Fairways(hit: round.fairwaysHit, left: round.fairwaysLeft, right: round.fairwaysRight)
        let scoring = RoundSummary.Scoring(eagles: round.eagles, birdies: round.birdies, pars: round.pars,
                                           bogeys: round.bogeys, doubles: round.doubleBogeys, triplesPlus: round.triplesOrWorse)
        return RoundSummary(
            course: round.courseName?.trimmingCharacters(in: .whitespaces),
            tee: round.teeName,
            holesPlayed: round.holesPlayed,
            par: RoundMetrics.total(sortedHoles, \.par),
            gross: round.grossScore,
            toPar: round.toPar,
            outScore: round.outScore,
            inScore: round.inScore,
            net: options.includeHandicap ? round.netScore : nil,
            courseHandicap: options.includeHandicap ? round.courseHandicap : nil,
            fairways: fairways == .init() ? nil : fairways,
            gir: round.greensInRegulation,
            putts: round.putts,
            scoring: scoring == .init() ? nil : scoring,
            driveAvgM: round.driveAverageMeters,
            driveMaxM: round.driveMaxMeters,
            holes: options.includeHoles && !sortedHoles.isEmpty
                ? sortedHoles.map { .init(number: $0.holeNumber ?? 0, par: $0.par, score: $0.grossScore, putts: $0.putts) }
                : nil
        )
    }

    /// The summary for a practice session: per-club averages, no shots.
    public static func practice(kind: String?, shots: [ShotSample]) -> PracticeSummary {
        func mean(_ values: [Double]) -> Double? { values.isEmpty ? nil : values.reduce(0, +) / Double(values.count) }
        let clubs = Dictionary(grouping: shots, by: \.club).map { club, group in
            PracticeSummary.Club(club: club, shots: group.count,
                                 avgCarryM: mean(group.compactMap(\.carry)),
                                 avgBallSpeedMps: mean(group.compactMap(\.ballSpeed)),
                                 avgSmash: mean(group.compactMap(\.smashFactor)))
        }
        .sorted { ($0.avgCarryM ?? -1, $1.club) > ($1.avgCarryM ?? -1, $0.club) }
        return PracticeSummary(sessionKind: kind.map(Metrics.kindLabel), shots: shots.count,
                               topBallSpeedMps: shots.compactMap(\.ballSpeed).max(), clubs: clubs)
    }

    /// A post row for a finished round, or nil when the round is unfinished.
    public static func roundPost(_ round: RoundFacts, visibility: PostVisibility, caption: String? = nil,
                                 options: SharingOptions = .init(), ownerID: UUID? = nil) -> NewPost<RoundSummary>? {
        guard let summary = self.round(round, options: options) else { return nil }
        return NewPost(ownerId: ownerID, kind: .round, source: source, sourceId: sourceID(forTrackManID: round.id),
                       playedAt: round.date, visibility: visibility, caption: cleanCaption(caption),
                       courseName: summary.course, holesPlayed: round.holesPlayed, grossScore: round.grossScore,
                       toPar: round.toPar, shotCount: nil, summary: summary, summaryVersion: RoundSummary.version)
    }

    /// A post row for a practice session.
    public static func practicePost(sessionID: String, date: Date, kind: String?, shots: [ShotSample],
                                    visibility: PostVisibility, caption: String? = nil, ownerID: UUID? = nil) -> NewPost<PracticeSummary> {
        let summary = practice(kind: kind, shots: shots)
        return NewPost(ownerId: ownerID, kind: .practice, source: source, sourceId: sourceID(forTrackManID: sessionID),
                       playedAt: date, visibility: visibility, caption: cleanCaption(caption),
                       courseName: nil, holesPlayed: nil, grossScore: nil, toPar: nil,
                       shotCount: summary.shots, summary: summary, summaryVersion: PracticeSummary.version)
    }

    /// The encoder for posts: snake_case keys and ISO 8601 dates, as Postgres expects.
    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    static func cleanCaption(_ caption: String?) -> String? {
        guard let trimmed = caption?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(500))
    }
}
