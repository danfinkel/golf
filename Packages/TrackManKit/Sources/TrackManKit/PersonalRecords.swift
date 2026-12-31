import Foundation

/// One all-time best: what it is, when it was set, and what it beat.
public struct PersonalRecord: Sendable, Equatable, Identifiable {
    public enum Kind: String, CaseIterable, Sendable {
        case best18, best9, mostBirdies, fewestPutts18, fewestPutts9, mostGreens18, mostGreens9, lowestHandicap
        case longestDrive, longestPracticeDrive, clubSpeed, ballSpeed

        /// Low scores, putts and handicaps win; everything else, more is better.
        var lowerIsBetter: Bool {
            switch self {
            case .best18, .best9, .fewestPutts18, .fewestPutts9, .lowestHandicap: return true
            default: return false
            }
        }

        public var isScoring: Bool {
            switch self {
            case .longestDrive, .longestPracticeDrive, .clubSpeed, .ballSpeed: return false
            default: return true
            }
        }

        public var label: String {
            switch self {
            case .best18: return "Best round, 18 holes"
            case .best9: return "Best round, 9 holes"
            case .mostBirdies: return "Most birdies in a round"
            case .fewestPutts18: return "Fewest putts, 18 holes"
            case .fewestPutts9: return "Fewest putts, 9 holes"
            case .mostGreens18: return "Most greens hit, 18 holes"
            case .mostGreens9: return "Most greens hit, 9 holes"
            case .lowestHandicap: return "Lowest handicap"
            case .longestDrive: return "Longest drive on the course"
            case .longestPracticeDrive: return "Longest drive in practice"
            case .clubSpeed: return "Highest club speed"
            case .ballSpeed: return "Highest ball speed"
            }
        }
    }

    /// Where the record was set, so the app can open it.
    public enum Source: Sendable, Equatable {
        case round(id: String)
        case practiceShot(id: String, sessionID: String)
        case handicap
    }

    public let kind: Kind
    /// As shown: strokes, counts, yards or mph rounded to whole numbers,
    /// handicaps to a tenth.
    public let value: Double
    public let date: Date
    public let source: Source
    /// The club, for shots.
    public let club: String?
    /// The record this one broke; nil when it's the first of its kind.
    public let previous: Double?

    public var id: String { kind.rawValue }

    /// How long a broken record is called new.
    public static let newDays = 14

    /// Set in the last two weeks by beating an earlier best. A golfer's
    /// first round sets every record, so firsts aren't new.
    public func isNew(now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard previous != nil, let cutoff = calendar.date(byAdding: .day, value: -Self.newDays, to: now) else { return false }
        return date >= cutoff
    }
}

/// All-time bests over finished rounds, practice shots and handicap updates.
public struct PersonalRecords: Sendable, Equatable {
    /// A finished round. Distances are meters, speeds m/s.
    public struct Round: Sendable {
        let id: String
        let date: Date
        let holesPlayed: Int?
        let grossScore: Int?
        let birdies: Int?
        let putts: Int?
        let greens: Int?
        let longestDrive: Double?
        let topBallSpeed: Double?

        public init(id: String, date: Date, holesPlayed: Int?, grossScore: Int? = nil, birdies: Int? = nil, putts: Int? = nil,
                    greens: Int? = nil, longestDrive: Double? = nil, topBallSpeed: Double? = nil) {
            self.id = id
            self.date = date
            self.holesPlayed = holesPlayed
            self.grossScore = grossScore
            self.birdies = birdies
            self.putts = putts
            self.greens = greens
            self.longestDrive = longestDrive
            self.topBallSpeed = topBallSpeed
        }
    }

    /// A shot from practice or a round. Distances are meters, speeds m/s.
    public struct Shot: Sendable {
        let source: PersonalRecord.Source
        let date: Date
        let club: String?
        let clubSpeed: Double?
        let ballSpeed: Double?
        let total: Double?

        public init(source: PersonalRecord.Source, date: Date, club: String?, clubSpeed: Double? = nil,
                    ballSpeed: Double? = nil, total: Double? = nil) {
            self.source = source
            self.date = date
            self.club = club
            self.clubSpeed = clubSpeed
            self.ballSpeed = ballSpeed
            self.total = total
        }

        /// False when the speeds can't both be right. The radar sometimes
        /// misreads one, and a single misread would be a record forever.
        var isPlausible: Bool {
            guard let clubSpeed, clubSpeed > 0, let ballSpeed, ballSpeed > 0 else { return true }
            return (0.9...1.6).contains(ballSpeed / clubSpeed)
        }
    }

    /// In `PersonalRecord.Kind` order; kinds with no data are left out.
    public let all: [PersonalRecord]

    public subscript(kind: PersonalRecord.Kind) -> PersonalRecord? { all.first { $0.kind == kind } }

    public var scoring: [PersonalRecord] { all.filter(\.kind.isScoring) }
    public var power: [PersonalRecord] { all.filter { !$0.kind.isScoring } }

    /// The three to show on a card: a best round, a longest drive and a top
    /// speed, with others standing in for any that are missing.
    public var highlights: [PersonalRecord] {
        let picks = [self[.best18] ?? self[.best9], self[.longestDrive] ?? self[.longestPracticeDrive],
                     self[.clubSpeed] ?? self[.ballSpeed], self[.lowestHandicap], self[.mostBirdies]]
        return Array(picks.compactMap { $0 }.prefix(3))
    }

    public init(rounds: [Round], shots: [Shot], handicaps: [(date: Date, value: Double)]) {
        var entries: [PersonalRecord.Kind: [Entry]] = [:]
        /// Zeros are what TrackMan sends for "not recorded", so they never count.
        func add(_ kind: PersonalRecord.Kind, _ value: Double?, _ date: Date, _ source: PersonalRecord.Source, club: String? = nil) {
            guard let value, value.isFinite, value > 0 else { return }
            entries[kind, default: []].append(Entry(value: value, date: date, source: source, club: club))
        }
        let mph = Units.mphPerMetersPerSecond

        for round in rounds {
            let source = PersonalRecord.Source.round(id: round.id)
            func count(_ kind: PersonalRecord.Kind, _ count: Int?) { add(kind, count.map(Double.init), round.date, source) }
            if round.holesPlayed == 18 {
                count(.best18, round.grossScore)
                count(.fewestPutts18, round.putts)
                count(.mostGreens18, round.greens)
            } else if round.holesPlayed == 9 {
                count(.best9, round.grossScore)
                count(.fewestPutts9, round.putts)
                count(.mostGreens9, round.greens)
            }
            count(.mostBirdies, round.birdies)
            add(.longestDrive, round.longestDrive.map { Units.yards(fromMeters: $0).rounded() }, round.date, source)
            add(.ballSpeed, round.topBallSpeed.map { ($0 * mph).rounded() }, round.date, source)
        }
        for shot in shots where !BagMetrics.isPutter(shot.club ?? "") && shot.isPlausible {
            add(.clubSpeed, shot.clubSpeed.map { ($0 * mph).rounded() }, shot.date, shot.source, club: shot.club)
            add(.ballSpeed, shot.ballSpeed.map { ($0 * mph).rounded() }, shot.date, shot.source, club: shot.club)
            // A course drive's record is the round's own longest drive.
            if case .practiceShot = shot.source, DriverMetrics.isDriver(shot.club) {
                add(.longestPracticeDrive, shot.total.map { Units.yards(fromMeters: $0).rounded() }, shot.date, shot.source, club: shot.club)
            }
        }
        // A handicap can be zero or better than scratch, so it skips the check above.
        entries[.lowestHandicap] = handicaps.filter { $0.value.isFinite }.map {
            Entry(value: ($0.value * 10).rounded() / 10, date: $0.date, source: .handicap, club: nil)
        }
        all = PersonalRecord.Kind.allCases.compactMap { kind in entries[kind].flatMap { Self.record(kind, $0) } }
    }

    private struct Entry {
        let value: Double
        let date: Date
        let source: PersonalRecord.Source
        let club: String?
    }

    /// Walks the entries in date order. Matching a record doesn't take it:
    /// the first time keeps it.
    private static func record(_ kind: PersonalRecord.Kind, _ entries: [Entry]) -> PersonalRecord? {
        var best: Entry?
        var previous: Double?
        for entry in entries.sorted(by: { $0.date < $1.date }) {
            if let held = best {
                guard kind.lowerIsBetter ? entry.value < held.value : entry.value > held.value else { continue }
                // Beating a best set earlier in the same round or session
                // keeps what stood before it.
                if held.source.container != entry.source.container || held.source == .handicap { previous = held.value }
            }
            best = entry
        }
        return best.map {
            PersonalRecord(kind: kind, value: $0.value, date: $0.date, source: $0.source, club: $0.club, previous: previous)
        }
    }
}

extension PersonalRecord.Source {
    /// The round or session, so climbing speeds within one don't each count
    /// as breaking a record.
    var container: String? {
        switch self {
        case .round(let id): return "round " + id
        case .practiceShot(_, let sessionID): return "session " + sessionID
        case .handicap: return nil
        }
    }
}
