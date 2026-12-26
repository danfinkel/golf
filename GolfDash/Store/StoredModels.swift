import Foundation
import SwiftData
import TrackManKit

/// A course round cached on device. Distances stay in meters, as TrackMan
/// returns them, and are converted for display.
@Model
final class StoredRound {
    @Attribute(.unique) var id: String
    var date: Date
    var courseName: String?
    var teeName: String?
    var holesPlayed: Int?
    var isCompleted: Bool
    var grossScore: Int?
    var toPar: Int?
    var driveAverageMeters: Double?
    var driveMaxMeters: Double?
    var netScore: Int?
    var courseHandicap: Double?
    var fairwaysHit: Int?
    var fairwaysLeft: Int?
    var fairwaysRight: Int?
    var greensInRegulation: Int?
    var putts: Int?
    var topBallSpeedMetersPerSecond: Double?
    var outScore: Int?
    var inScore: Int?
    var eagles: Int?
    var birdies: Int?
    var pars: Int?
    var bogeys: Int?
    var doubleBogeys: Int?
    var triplesOrWorse: Int?
    /// The scorecard's holes as JSON; nil until a sync has fetched them.
    var holesData: Data?
    /// Bumped when the hole query gains fields (2 added each hole's shots,
    /// 4 added where each shot hit the face, 5 where each shot started and
    /// finished).
    var holesVersion: Int = 0
    static let currentHolesVersion = 5
    /// The social post made from this round, once shared.
    var sharedPostID: String?

    init(id: String, date: Date) {
        self.id = id
        self.date = date
        self.isCompleted = false
    }

    func update(from card: Scorecard, date: Date) {
        self.date = date
        courseName = card.course?.displayName?.trimmingCharacters(in: .whitespaces)
        teeName = card.teeName
        holesPlayed = card.numberOfHolesPlayed
        isCompleted = card.isCompleted ?? false
        grossScore = card.grossScore
        toPar = card.toPar
        driveAverageMeters = card.stat?.driveAverage
        driveMaxMeters = card.stat?.driveMax
        netScore = card.netScore
        courseHandicap = card.courseHcp
        fairwaysHit = card.stat?.fairwayHitFairway
        fairwaysLeft = card.stat?.fairwayHitLeft
        fairwaysRight = card.stat?.fairwayHitRight
        greensInRegulation = card.stat?.greenInRegulation
        putts = card.stat?.numberOfPutts
        topBallSpeedMetersPerSecond = card.stat?.highestBallSpeed
        outScore = card.outScore
        inScore = card.inScore
        eagles = card.stat?.eagles
        birdies = card.stat?.birdies
        pars = card.stat?.pars
        bogeys = card.stat?.bogeys
        doubleBogeys = card.stat?.doubleBogeys
        triplesOrWorse = card.stat?.tripleBogeysOrWorse
        holesData = try? JSONEncoder().encode(card.holes ?? [])
        holesVersion = Self.currentHolesVersion
    }

    /// Adds what an imported scorecard knows, keeping what it doesn't
    /// mention: a rounds file and a holes file can come one after the other.
    func fill(from card: Scorecard, date: Date) {
        self.date = date
        let stat = card.stat
        courseName = card.course?.displayName ?? courseName
        teeName = card.teeName ?? teeName
        holesPlayed = card.numberOfHolesPlayed ?? holesPlayed
        isCompleted = isCompleted || card.isCompleted ?? false
        grossScore = card.grossScore ?? grossScore
        toPar = card.toPar ?? toPar
        driveAverageMeters = stat?.driveAverage ?? driveAverageMeters
        driveMaxMeters = stat?.driveMax ?? driveMaxMeters
        netScore = card.netScore ?? netScore
        courseHandicap = card.courseHcp ?? courseHandicap
        fairwaysHit = stat?.fairwayHitFairway ?? fairwaysHit
        fairwaysLeft = stat?.fairwayHitLeft ?? fairwaysLeft
        fairwaysRight = stat?.fairwayHitRight ?? fairwaysRight
        greensInRegulation = stat?.greenInRegulation ?? greensInRegulation
        putts = stat?.numberOfPutts ?? putts
        topBallSpeedMetersPerSecond = stat?.highestBallSpeed ?? topBallSpeedMetersPerSecond
        outScore = card.outScore ?? outScore
        inScore = card.inScore ?? inScore
        eagles = stat?.eagles ?? eagles
        birdies = stat?.birdies ?? birdies
        pars = stat?.pars ?? pars
        bogeys = stat?.bogeys ?? bogeys
        doubleBogeys = stat?.doubleBogeys ?? doubleBogeys
        triplesOrWorse = stat?.tripleBogeysOrWorse ?? triplesOrWorse
        if let holes = card.holes, !holes.isEmpty { holesData = try? JSONEncoder().encode(holes) }
    }

    /// Whether these are one round, once imported and once synced: the same
    /// start, or the same score on the same course that day (files often
    /// give no time).
    func isSameRound(date other: Date, course: String?, score: Int?) -> Bool {
        if abs(date.timeIntervalSince(other)) < 60 { return true }
        guard let score, score == grossScore, let course, let courseName else { return false }
        return Calendar.current.isDate(date, inSameDayAs: other)
            && course.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(courseName) == .orderedSame
    }

    var holes: [Scorecard.Hole] {
        guard let holesData else { return [] }
        return (try? JSONDecoder().decode([Scorecard.Hole].self, from: holesData)) ?? []
    }

    /// Completed, or a full 9 or 18 holes. Unfinished rounds are left out
    /// of every screen and stat.
    var isFinished: Bool { RoundMetrics.isFinished(isCompleted: isCompleted, holesPlayed: holesPlayed) }

    var toParLabel: String? { toPar.map(RoundMetrics.toParLabel) }

    /// "6,412 yds": the length of the holes played, when TrackMan sent hole lengths.
    /// List rows read this on every redraw, so it's cached rather than
    /// decoding the whole scorecard, shots included, each time.
    var yardageLabel: String? { RoundYardage.yards(for: self).map(RoundMetrics.yardageLabel) }

    /// The round's swings, putts left out, for swing counts; nil when
    /// TrackMan recorded no shots. Practice counts leave rounds out.
    var swingSample: ActivitySample? {
        guard let swings = RoundYardage.swings(for: self), swings > 0 else { return nil }
        return ActivitySample(id: id, typename: "CoursePlayActivity", kind: "Round", date: date, strokeCount: swings)
    }

    var sample: RoundSample { RoundSample(id: id, date: date, driveAverageMeters: driveAverageMeters) }
}

/// Yards played and swings per round, worked out once per scorecard. Only a
/// hole's length and score and its shots' clubs are decoded.
enum RoundYardage {
    private struct HoleLength: Decodable {
        let distance: Double?
        let grossScore: Int?
        let shots: [Shot]?

        struct Shot: Decodable { let club: String? }
    }

    /// Keyed by round id; the scorecard's size tells when it was re-synced.
    private nonisolated(unsafe) static var cache: [String: (size: Int, yards: Int?, swings: Int)] = [:]
    private static let lock = NSLock()

    static func yards(for round: StoredRound) -> Int? { figures(for: round)?.yards }

    static func swings(for round: StoredRound) -> Int? { figures(for: round)?.swings }

    private static func figures(for round: StoredRound) -> (size: Int, yards: Int?, swings: Int)? {
        guard let data = round.holesData else { return nil }
        let id = round.id
        if let hit = lock.withLock({ cache[id] }), hit.size == data.count { return hit }
        let holes = (try? JSONDecoder().decode([HoleLength].self, from: data)) ?? []
        let yards = RoundMetrics.yardsPlayed(holes.map {
            Scorecard.Hole(holeNumber: nil, par: nil, distance: $0.distance, grossScore: $0.grossScore)
        })
        let swings = RoundMetrics.swings(clubs: holes.flatMap { $0.shots ?? [] }.map(\.club))
        let figures = (size: data.count, yards: yards, swings: swings)
        lock.withLock { cache[id] = figures }
        return figures
    }
}

@Model
final class StoredActivity {
    @Attribute(.unique) var id: String
    var typename: String
    var kind: String?
    var date: Date
    var strokeCount: Int?
    /// True once this session's shots are stored as StoredShot rows.
    var shotsFetched: Bool = false
    /// Which version of the shot fields was downloaded; sessions below
    /// `SyncService.shotFieldsVersion` are fetched again.
    var shotFieldsVersion: Int = 0
    /// The social post made from this session, once shared.
    var sharedPostID: String?
    /// The round this "Simulator" session is TrackMan's copy of, when it
    /// is one (see `SessionSorting`). Copies aren't practice.
    var roundID: String?
    /// `SimulatorTheme` raw value, when the golfer picked one.
    var theme: String?

    init(id: String, typename: String, date: Date) {
        self.id = id
        self.typename = typename
        self.date = date
    }

    func update(from activity: Activity, date: Date) {
        typename = activity.typename
        kind = activity.kind
        self.date = date
        strokeCount = activity.strokeCount
    }

    /// Whether these are one session, once imported and once synced.
    func isSameSession(date other: Date, shots: Int?) -> Bool {
        if abs(date.timeIntervalSince(other)) < 60 { return true }
        guard let shots, shots > 0 else { return false }
        return shots == strokeCount && Calendar.current.isDate(date, inSameDayAs: other)
    }

    var sample: ActivitySample {
        ActivitySample(id: id, typename: typename, kind: label, date: date, strokeCount: strokeCount)
    }
}

/// One practice shot, kept in TrackMan's SI units.
@Model
final class StoredShot {
    /// "<activity id>#<index>", stable across syncs.
    @Attribute(.unique) var id: String
    var activityID: String
    var date: Date
    var club: String
    var clubSpeed: Double?
    var ballSpeed: Double?
    var smashFactor: Double?
    var launchAngle: Double?
    var attackAngle: Double?
    var spinRate: Double?
    var carry: Double?
    var total: Double?
    var carrySide: Double?
    // Added for the deep dive.
    var clubPath: Double?
    var faceAngle: Double?
    var faceToPath: Double?
    var dynamicLoft: Double?
    var launchDirection: Double?
    var spinAxis: Double?
    var totalSide: Double?
    var curve: Double?
    var maxHeight: Double?
    var impactOffset: Double?
    var impactHeight: Double?

    init(activityID: String, index: Int, sessionDate: Date, stroke: Stroke) {
        id = "\(activityID)#\(index)"
        self.activityID = activityID
        date = stroke.date ?? sessionDate
        club = stroke.club ?? "Unknown"
        let m = stroke.measurement
        clubSpeed = m?.clubSpeed
        ballSpeed = m?.ballSpeed
        smashFactor = m?.smashFactor
        launchAngle = m?.launchAngle
        attackAngle = m?.attackAngle
        spinRate = m?.spinRate
        carry = m?.carry
        total = m?.total
        carrySide = m?.carrySide
        clubPath = m?.clubPath
        faceAngle = m?.faceAngle
        faceToPath = m?.faceToPath
        dynamicLoft = m?.dynamicLoft
        launchDirection = m?.launchDirection
        spinAxis = m?.spinAxis
        totalSide = m?.totalSide
        curve = m?.curve
        maxHeight = m?.maxHeight
        impactOffset = m?.impactOffset
        impactHeight = m?.impactHeight
    }

    /// Everything measured on this shot, for the deep dive.
    var record: ShotRecord {
        let pairs: [(ShotMetric, Double?)] = [
            (.clubSpeed, clubSpeed), (.ballSpeed, ballSpeed), (.smashFactor, smashFactor),
            (.attackAngle, attackAngle), (.clubPath, clubPath), (.faceAngle, faceAngle), (.faceToPath, faceToPath),
            (.dynamicLoft, dynamicLoft), (.launchAngle, launchAngle), (.launchDirection, launchDirection),
            (.spinRate, spinRate), (.spinAxis, spinAxis), (.carry, carry), (.total, total),
            (.carrySide, carrySide), (.totalSide, totalSide), (.curve, curve), (.maxHeight, maxHeight),
            (.impactOffset, impactOffset), (.impactHeight, impactHeight),
        ]
        var values: [ShotMetric: Double] = [:]
        for (metric, value) in pairs { if let value { values[metric] = value } }
        return ShotRecord(sessionID: activityID, date: date, club: club, values: values)
    }

    var sample: ShotSample {
        ShotSample(date: date, club: club, clubSpeed: clubSpeed, ballSpeed: ballSpeed, smashFactor: smashFactor,
                   launchAngle: launchAngle, attackAngle: attackAngle, spinRate: spinRate,
                   carry: carry, total: total, carrySide: carrySide)
    }
}

/// One entry of the TrackMan handicap history: the handicap after an
/// eligible round.
@Model
final class StoredHandicap {
    @Attribute(.unique) var id: String
    var date: Date
    var value: Double
    var previous: Double?
    var scoreDifferential: Double?
    /// Whether the current handicap is averaged from this round (TrackMan
    /// uses the best 8 of the latest 20). Changes as rounds are added; nil
    /// until a sync has fetched it.
    var isInAverage: Bool?

    init(record: HandicapRecord, date: Date, value: Double) {
        id = record.id
        self.date = date
        self.value = value
        previous = record.hcpOld
        scoreDifferential = record.scoreDifferential
        isInAverage = record.isInAvg
    }
}

extension StoredRound {
    /// How hard this round's course played: TrackMan's course handicap and
    /// the handicap index going into the round (the latest one before it,
    /// else the earliest known). `history` is sorted oldest first.
    func courseDifficulty(history: [StoredHandicap]) -> CourseDifficulty? {
        guard let courseHandicap else { return nil }
        let index = history.last { $0.date < date }?.value ?? history.first.map { $0.previous ?? $0.value }
        return index.map { CourseDifficulty(courseHandicap: courseHandicap, index: $0) }
    }
}

extension Array where Element == StoredRound {
    /// Each round's course difficulty, in order, for `StrokesGained.analyze`.
    func courseDifficulties(history: [StoredHandicap]) -> [CourseDifficulty?] {
        map { $0.courseDifficulty(history: history) }
    }
}
