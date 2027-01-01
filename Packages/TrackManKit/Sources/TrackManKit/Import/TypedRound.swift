import Foundation

/// A round the player typed in: no file and no TrackMan. It's stored like an
/// imported one, so every page, the export and a later sync treat it the same.
public struct TypedRound: Sendable, Equatable {
    /// Typed rounds have ids of their own, so removing imported files can
    /// leave them: there's no file to bring them back from.
    static let idPrefix = CSVImporter.roundPrefix + "typed:"

    public static func isTyped(_ id: String) -> Bool { id.hasPrefix(idPrefix) }
    public static func newID() -> String { idPrefix + UUID().uuidString.lowercased() }

    public var date: Date
    public var course: String
    /// 9 or 18.
    public var holes: Int
    public var par: Int
    public var score: Int?
    public var putts: Int?
    public var greens: Int?
    /// The player's handicap after the round; a plus handicap is negative.
    public var handicap: Double?

    public init(date: Date, course: String = "", holes: Int = 18, par: Int = 72, score: Int? = nil,
                putts: Int? = nil, greens: Int? = nil, handicap: Double? = nil) {
        self.date = date
        self.course = course
        self.holes = holes
        self.par = par
        self.score = score
        self.putts = putts
        self.greens = greens
        self.handicap = handicap
    }

    /// What to fix before it can be saved; nil when it's ready.
    public var problem: String? {
        guard let score else { return "Enter your score." }
        if !(holes == 9 ? 27...45 : 54...90).contains(par) { return "Check the par: \(par) is unusual for \(holes) holes." }
        if !(holes...holes * 15).contains(score) { return "Check the score: \(score) doesn't fit \(holes) holes." }
        if let putts, !(0...score).contains(putts) { return "There can't be more putts than strokes." }
        if let greens, !(0...holes).contains(greens) { return "There are only \(holes) greens to hit." }
        if let handicap, !(-10...54).contains(handicap) { return "Handicaps run from +10 to 54." }
        return nil
    }

    public func scorecard(id: String) -> Scorecard {
        let time = ImportReader.timestamp(date)
        let name = course.trimmingCharacters(in: .whitespacesAndNewlines)
        return Scorecard(
            id: id, createdAt: time, startedAt: time,
            course: name.isEmpty ? nil : Scorecard.Course(displayName: name), teeName: nil,
            par: par, numberOfHolesPlayed: holes, isCompleted: true,
            grossScore: score, netScore: nil, toPar: score.map { $0 - par },
            outScore: nil, inScore: nil, courseHcp: nil,
            stat: Scorecard.Stat(
                driveAverage: nil, driveMax: nil, highestBallSpeed: nil,
                fairwayHitFairway: nil, fairwayHitLeft: nil, fairwayHitRight: nil,
                greenInRegulation: greens, numberOfPutts: putts,
                eagles: nil, birdies: nil, pars: nil, bogeys: nil, doubleBogeys: nil, tripleBogeysOrWorse: nil),
            holes: [])
    }

    /// The round, and the handicap if there is one, ready to store.
    public func result(id: String = TypedRound.newID(), calendar: Calendar = .current) -> ImportResult {
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        let stamp = String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
        let records = handicap.map {
            [HandicapRecord(id: CSVImporter.handicapPrefix + stamp, createdAt: ImportReader.timestamp(date), hcpNew: $0)]
        }
        return ImportResult(files: [], sessions: [], rounds: [scorecard(id: id)], handicaps: records ?? [],
                            assumedUnits: nil, needsSessionDate: false)
    }

    /// Reads "12.4", "12,4", or "+1.2" for a plus handicap.
    public static func handicap(from text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(trimmed), value.isFinite else { return nil }
        return trimmed.hasPrefix("+") ? -value : value
    }
}
