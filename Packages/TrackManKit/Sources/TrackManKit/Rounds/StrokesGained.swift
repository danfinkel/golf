import Foundation

/// Where a shot is played from, read from TrackMan's lie names.
public enum Lie: String, Sendable, Equatable, CaseIterable {
    case tee, fairway, rough, sand, recovery, fringe, green, penalty

    /// TrackMan lie strings look like "Tee", "Fairway", "Green", or enum
    /// style "FAIRWAY", "LIGHT_ROUGH"; match loosely.
    public init?(trackMan raw: String?) {
        guard var raw = raw?.lowercased().replacingOccurrences(of: "_", with: " "), !raw.isEmpty else { return nil }
        // "Greenside bunker" and "greenside rough" are near the green, not on it.
        let nearGreen = raw.contains("greenside") || raw.contains("green side") || raw.contains("around green")
        if nearGreen {
            raw = raw.replacingOccurrences(of: "greenside", with: " ")
                .replacingOccurrences(of: "green side", with: " ")
                .replacingOccurrences(of: "around green", with: " ")
        }
        if raw.contains("bunker") || raw.contains("sand") || raw.contains("trap") { self = .sand }
        else if raw.contains("fringe") || raw.contains("apron") || raw.contains("collar") || raw.contains("frog") { self = .fringe }
        else if raw.contains("green") || raw.contains("putting") { self = .green }
        else if raw.contains("water") || raw.contains("penalty") || raw.contains("hazard") || raw.contains("bounds")
                    || raw == "ob" || raw.contains("lost") || raw.contains("unplayable") { self = .penalty }
        else if raw.contains("tree") || raw.contains("recovery") || raw.contains("wood") || raw.contains("forest") { self = .recovery }
        else if raw.contains("rough") || raw.contains("cut") || raw.contains("semi") || raw.contains("intermediate")
                    || raw.contains("native") || raw.contains("fescue") || raw.contains("heather") || raw.contains("waste")
                    || raw.contains("path") || raw.contains("dirt") || raw.contains("bare") || raw.contains("grass") { self = .rough }
        else if raw.contains("tee") { self = .tee }
        else if raw.contains("fairway") || raw.contains("drop") { self = .fairway }
        // A bare "greenside" lie: just off the green.
        else if nearGreen { self = .fringe }
        else { return nil }
    }

    /// Final-lie names that mean the ball went in.
    public static func isHoled(_ raw: String?) -> Bool {
        guard let raw = raw?.lowercased() else { return false }
        return raw.contains("hole") || raw.contains("cup") || raw == "in"
    }
}

/// Why a hole with tracked shots couldn't be followed tee to cup.
public enum SkipReason: String, CaseIterable, Sendable {
    case noLength, noScore, noShots, missingDistance, doesNotAddUp, offGreen, puttTooLong

    public var explanation: String {
        switch self {
        case .noLength: return "the hole has no length on the scorecard"
        case .noScore: return "the hole has no score"
        case .noShots: return "no shots were tracked"
        case .missingDistance: return "a shot has no distance to the pin"
        case .doesNotAddUp: return "the tracked shots don't add up to the score"
        case .offGreen: return "the last tracked shot isn't on the green"
        case .puttTooLong: return "a putt would start over 120 feet from the pin, so the distances don't line up"
        }
    }
}

public struct SkippedHoles: Sendable, Equatable {
    public let reason: SkipReason
    public let holes: Int
}

/// Reads TrackMan's distanceFromPin for each shot of a hole.
enum PinDistances {
    /// Distance to the pin where each shot finished, meters; nil if unknown.
    ///
    /// Measured from TrackMan's shot positions when it sent them. Otherwise
    /// it comes from distanceFromPin, or is estimated from how far each ball
    /// went (`backFromCup`).
    ///
    /// For distanceFromPin, TrackMan may report the distance where a shot finished or where it
    /// started. Both readings are checked against how far each ball went,
    /// and the one that agrees is used. Without travel distances, a reading
    /// that puts a ball on the green more than `maxPuttYards` out loses to
    /// one that doesn't: read the wrong way, every shot is placed one shot
    /// late, so the first putt starts from where the approach was hit and
    /// putting looks far better than a tour pro's. Failing that, a first
    /// value close to the hole length means "where it started". Gaps are
    /// filled from the start distance and how far the ball went.
    static func finishes(_ shots: [Scorecard.HoleShot], holeMeters: Double, score: Int? = nil,
                         pin: Scorecard.Position? = nil) -> [Double?] {
        if let measured = measured(shots, holeMeters: holeMeters, pin: pin) { return measured }
        let reported = shots.map { $0.measurement?.distanceFromPin }
        if reported.allSatisfy({ $0 == nil }) {
            return backFromCup(shots, score: score)
        }
        let travel = shots.map { $0.measurement?.total ?? $0.total ?? $0.measurement?.carry }
        let asFinish = reported
        let asStart = Array(reported.dropFirst()) + [nil]

        let useStart: Bool
        let finishFit = misfit(asFinish, travel: travel, holeMeters: holeMeters)
        let startFit = misfit(asStart, travel: travel, holeMeters: holeMeters)
        let finishLongPutts = longPutts(asFinish, shots: shots)
        let startLongPutts = longPutts(asStart, shots: shots)
        if let finishFit, let startFit {
            useStart = startFit < finishFit
        } else if (finishLongPutts == 0) != (startLongPutts == 0) {
            useStart = startLongPutts == 0
        } else {
            useStart = shots.count > 1 && reported[0].map { abs($0 - holeMeters) / holeMeters < 0.15 } == true
        }

        var result = useStart ? asStart : asFinish
        var start = holeMeters
        for index in result.indices {
            if result[index] == nil, index < result.count - 1, let moved = travel[index], moved > 0 {
                result[index] = abs(start - moved)
            }
            if let end = result[index] { start = end }
        }
        return result
    }

    /// Distances from TrackMan's own positions, or nil when a position is
    /// missing or they don't fit the rest of the hole. A shot "finishes" where
    /// the next one is played from, which after a penalty is the drop.
    static func measured(_ shots: [Scorecard.HoleShot], holeMeters: Double, pin: Scorecard.Position?) -> [Double?]? {
        guard let first = shots.first, let last = shots.last else { return nil }
        let holed = Lie.isHoled(last.finalLie)
        guard let pin = pin ?? (holed ? last.finalPosition : nil) else { return nil }

        // The tee must be about a hole's length from the pin. A dogleg is
        // shorter in a straight line than on the scorecard.
        guard let tee = first.launchPosition?.distance(to: pin), tee > holeMeters * 0.5, tee < holeMeters * 1.15 + 10 else { return nil }
        // A holed ball must be at the pin.
        if holed, let left = last.finalPosition?.distance(to: pin), left > 3 { return nil }
        // Each ball must have gone about as far as TrackMan says it did.
        for shot in shots {
            guard let went = shot.total, let moved = shot.finalPosition.flatMap({ shot.launchPosition?.distance(to: $0) }) else { continue }
            if abs(moved - went) > max(5, went * 0.15) { return nil }
        }

        var result: [Double?] = []
        for (index, shot) in shots.enumerated() {
            if index == shots.count - 1, holed {
                result.append(0)
                continue
            }
            let next = index + 1 < shots.count ? shots[index + 1].launchPosition : nil
            guard let left = next?.distance(to: pin) ?? shot.finalPosition?.distance(to: pin) else { return nil }
            // Not in the hole, however close it stopped.
            result.append(max(left, 0.1))
        }
        return result
    }

    /// Where a ball is left for a tap-in after the last tracked putt, meters
    /// (2 feet).
    static let tapInMeters = 0.6

    /// Without any distanceFromPin, positions are worked back from the cup
    /// with each shot's ground distance (TrackMan's GPS `total`, start to
    /// finish): a shot starts its own length plus the next start from the
    /// pin. Adding up from the tee instead piles every shot's sideways miss
    /// onto the putts, which then start 20 to 40 yards out and make putting
    /// look better than a tour pro's.
    ///
    /// The anchor is the cup when the last shot was holed, or a tap-in when
    /// it was a putt and the score leaves one stroke. Otherwise where the
    /// ball sits on the green is unknown, and every finish is nil.
    static func backFromCup(_ shots: [Scorecard.HoleShot], score: Int?) -> [Double?] {
        guard let last = shots.last else { return [] }
        var result = [Double?](repeating: nil, count: shots.count)
        let lastNumber = last.shotNumber ?? shots.count
        let lastFromGreen = Lie(trackMan: last.launchLie) == .green || StrokesGained.isPutter(last.club)
        if Lie.isHoled(last.finalLie) {
            result[shots.count - 1] = 0
        } else if lastFromGreen, let score, score - lastNumber == 1 {
            result[shots.count - 1] = tapInMeters
        } else {
            return result
        }
        for index in stride(from: shots.count - 1, to: 0, by: -1) {
            guard let after = result[index], let moved = groundDistance(shots[index]) else { break }
            result[index - 1] = after + moved
        }
        return result
    }

    /// How far a shot went over the ground, meters: TrackMan's own start to
    /// finish distance, else the launch monitor's total or carry.
    static func groundDistance(_ shot: Scorecard.HoleShot) -> Double? {
        shot.total ?? shot.measurement?.total ?? shot.measurement?.carry
    }

    /// Longest putt that is believable, yards (120 feet).
    static let maxPuttYards = 40.0

    /// Shots that finish on the green, or are played from it (by launch
    /// lie, or a putter), more than `maxPuttYards` from the pin under this
    /// reading.
    static func longPutts(_ finishes: [Double?], shots: [Scorecard.HoleShot]) -> Int {
        func tooFar(_ meters: Double?) -> Bool { meters.map { Units.yards(fromMeters: $0) > maxPuttYards } ?? false }
        var count = 0
        for index in shots.indices {
            let shot = shots[index]
            if Lie(trackMan: shot.finalLie) == .green, tooFar(finishes[index]) { count += 1 }
            guard index > 0 else { continue }
            let fromGreen = Lie(trackMan: shot.launchLie).map { $0 == .green } ?? StrokesGained.isPutter(shot.club)
            if fromGreen, tooFar(finishes[index - 1]) { count += 1 }
        }
        return count
    }

    /// Average gap, meters, between how far each ball went and how much
    /// closer (or further) it ended up; nil with fewer than two checks.
    static func misfit(_ finishes: [Double?], travel: [Double?], holeMeters: Double) -> Double? {
        var start = holeMeters
        var total = 0.0
        var checks = 0
        for (index, finish) in finishes.enumerated() {
            guard let finish else { continue }
            if let moved = travel[index], moved > 1 {
                total += abs(abs(start - finish) - moved)
                checks += 1
            }
            start = finish
        }
        return checks >= 2 ? total / Double(checks) : nil
    }
}

/// Whose game strokes gained is measured against: a tour pro, a scratch
/// golfer, or a typical golfer of a given handicap.
public enum StrokesBaselineLevel: String, CaseIterable, Sendable, Identifiable {
    case tour, scratch, five, ten, fifteen, twenty, twentyFive

    public var id: String { rawValue }
    public static let storageKey = "strokesBaseline"
    public static let defaultValue = StrokesBaselineLevel.tour

    /// The handicap of the golfer this baseline describes; a tour pro is
    /// treated as a plus 3.
    public var handicap: Double {
        switch self {
        case .tour: return StrokesBaseline.tourHandicap
        case .scratch: return 0
        case .five: return 5
        case .ten: return 10
        case .fifteen: return 15
        case .twenty: return 20
        case .twentyFive: return 25
        }
    }

    public var title: String {
        switch self {
        case .tour: return "PGA Tour pro"
        case .scratch: return "Scratch golfer"
        default: return "\(Int(handicap)) handicap"
        }
    }

    /// For sentences: "vs a scratch golfer".
    public var phrase: String {
        switch self {
        case .tour: return "a tour pro"
        case .scratch: return "a scratch golfer"
        default: return "a \(Int(handicap)) handicap"
        }
    }
}

/// Expected strokes to hole out. The tour tables are approximate PGA Tour
/// averages after Mark Broadie's published tables. Off the green distances
/// are yards; on the green, feet.
///
/// Amateur baselines add strokes to the tour tables, by lie and distance,
/// in proportion to handicap. The added strokes are shaped after Broadie's
/// comparisons of tour players with 90-shooters (longer holes cost an
/// amateur more from the tee; 90-shooters two-putt from about 19 feet where
/// pros do from 33) and sized so a typical 6,800 yard course costs about one
/// stroke per handicap point more than a plus 3 tour pro. How those strokes
/// split between the parts of the game follows Arccos's breakdown for
/// typical amateurs: approach about 38%, driving 26%, putting 20% and short
/// game 16%. Approach shots are where amateurs lose the most, so the added
/// strokes grow quickly with distance from the fairway and rough. They are a
/// reasonable yardstick, not measured tables, so the useful read is which
/// part of the game loses the most, not the size of the number.
public enum StrokesBaseline {
    /// Tour pros are treated as plus 3 handicaps.
    public static let tourHandicap = -3.0
    /// The handicap whose added strokes are `extra(_:yards:)` exactly.
    public static let referenceHandicap = 18.0

    /// How much of `extra` a handicap adds: 0 for a tour pro, 1 for the
    /// reference handicap. Strokes gained is linear in this, which is what
    /// turns strokes gained into a handicap.
    static func level(handicap: Double) -> Double {
        (handicap - tourHandicap) / (referenceHandicap - tourHandicap)
    }

    static func handicap(level: Double) -> Double {
        tourHandicap + level * (referenceHandicap - tourHandicap)
    }

    /// Strokes a reference handicap needs on top of a tour pro from a lie.
    static func extra(_ lie: Lie, yards: Double) -> Double {
        let d = min(max(yards, 0), 300)
        switch lie {
        case .tee: return yards < 100 ? extra(.fairway, yards: yards) : 0.4 + 0.002 * min(yards, 650)
        case .fairway, .fringe: return 0.33 + 0.0025 * d
        case .rough, .penalty: return 0.38 + 0.0027 * d
        case .sand: return 0.62 + 0.002 * d
        case .recovery: return 0.52 + 0.003 * d
        case .green:
            let feet = yards * 3
            return 0.22 * min(max((feet - 1) / 5, 0), 1) + 0.002 * max(feet - 30, 0)
        }
    }

    /// Penalty strokes per 18 a typical golfer of this handicap takes.
    public static func penaltiesPer18(handicap: Double) -> Double {
        0.4 + 0.1 * (handicap - tourHandicap)
    }

    /// The handicap whose typical golfer takes this many penalty strokes
    /// per 18.
    static func handicap(penaltiesPer18: Double) -> Double {
        tourHandicap + (penaltiesPer18 - 0.4) / 0.1
    }

    /// Expected strokes from a lie for a golfer of the given handicap (a
    /// tour pro by default).
    public static func expected(_ lie: Lie, yards: Double, handicap: Double = tourHandicap) -> Double {
        let tour = tourExpected(lie, yards: yards)
        guard handicap != tourHandicap else { return tour }
        return tour + level(handicap: handicap) * extra(lie, yards: yards)
    }

    /// Expected strokes for a whole hole from the tee. Par 3 tee shots are
    /// approaches, so they start from the fairway table.
    static func holeStart(par: Int, yards: Double, handicap: Double) -> Double {
        par >= 4 ? expected(.tee, yards: yards, handicap: handicap) : expected(.fairway, yards: yards, handicap: handicap)
    }

    typealias Table = [(Double, Double)]

    static let tee: Table = [
        (100, 2.92), (120, 2.99), (140, 2.97), (160, 2.99), (180, 3.05), (200, 3.12), (220, 3.17),
        (240, 3.25), (260, 3.45), (280, 3.65), (300, 3.71), (320, 3.79), (340, 3.86), (360, 3.92),
        (380, 3.96), (400, 3.99), (420, 4.02), (440, 4.08), (460, 4.17), (480, 4.28), (500, 4.41),
        (520, 4.54), (540, 4.65), (560, 4.74), (580, 4.79), (600, 4.82),
    ]
    static let fairway: Table = [
        (0, 1.9), (5, 2.10), (10, 2.18), (20, 2.40), (40, 2.60), (60, 2.70), (80, 2.75), (100, 2.80),
        (120, 2.85), (140, 2.91), (160, 2.98), (180, 3.08), (200, 3.19), (220, 3.32), (240, 3.45),
        (260, 3.58), (280, 3.69), (300, 3.78), (350, 3.95), (400, 4.11), (500, 4.53), (600, 4.82),
    ]
    static let rough: Table = [
        (0, 2.1), (5, 2.30), (10, 2.40), (20, 2.59), (40, 2.78), (60, 2.91), (80, 2.96), (100, 3.02),
        (120, 3.08), (140, 3.15), (160, 3.23), (180, 3.31), (200, 3.42), (220, 3.53), (240, 3.64),
        (260, 3.74), (280, 3.83), (300, 3.90), (400, 4.30), (600, 5.0),
    ]
    static let sand: Table = [
        (0, 2.2), (5, 2.40), (10, 2.43), (20, 2.53), (40, 2.82), (60, 3.15), (80, 3.24), (100, 3.23),
        (120, 3.21), (140, 3.22), (160, 3.28), (180, 3.40), (200, 3.55), (220, 3.70), (240, 3.84),
        (260, 3.93), (300, 4.04), (400, 4.4),
    ]
    static let recovery: Table = [(0, 2.7), (50, 3.0), (100, 3.80), (200, 3.87), (300, 4.20), (400, 4.6)]
    static let green: Table = [
        (0, 1.0), (1, 1.0), (2, 1.01), (3, 1.04), (4, 1.13), (5, 1.23), (6, 1.34), (7, 1.42), (8, 1.50),
        (9, 1.56), (10, 1.61), (15, 1.78), (20, 1.87), (30, 1.98), (40, 2.06), (50, 2.14), (60, 2.21),
        (90, 2.40), (120, 2.6),
    ]

    /// Tour expected strokes from a lie. `yards` is distance to the pin; on
    /// the green it is converted to feet.
    static func tourExpected(_ lie: Lie, yards: Double) -> Double {
        switch lie {
        case .tee: return yards < 100 ? interpolate(fairway, yards) : interpolate(tee, yards)
        case .fairway, .fringe: return interpolate(fairway, yards)
        case .rough: return interpolate(rough, yards)
        case .sand: return interpolate(sand, yards)
        case .recovery: return interpolate(recovery, yards)
        case .green: return interpolate(green, yards * 3)
        // A penalty lie is played as a drop from rough, plus the stroke.
        case .penalty: return interpolate(rough, yards) + 1
        }
    }

    static func interpolate(_ table: Table, _ x: Double) -> Double {
        guard let first = table.first, let last = table.last else { return 0 }
        if x <= first.0 { return first.1 }
        if x >= last.0 { return last.1 }
        for (a, b) in zip(table, table.dropFirst()) where x <= b.0 {
            return a.1 + (b.1 - a.1) * (x - a.0) / (b.0 - a.0)
        }
        return last.1
    }
}

public enum StrokeCategory: String, CaseIterable, Sendable, Identifiable {
    case driving, approach, shortGame, putting
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .driving: return "Driving"
        case .approach: return "Approach"
        case .shortGame: return "Short game"
        case .putting: return "Putting"
        }
    }

    public var blurb: String {
        switch self {
        case .driving: return "Tee shots on par 4s and 5s"
        case .approach: return "Shots from over 50 yards, including par 3 tee shots"
        case .shortGame: return "Chips, pitches and bunker shots inside 50 yards"
        case .putting: return "Every stroke on the green"
        }
    }

    /// Shots starting this close to the pin, off the green, are short game.
    public static let shortGameYards = 50.0
}

public struct CategoryGain: Sendable, Equatable, Identifiable {
    public let category: StrokeCategory
    public let strokes: Double
    public let shots: Int
    /// Strokes gained per 18 holes analysed.
    public let per18: Double
    public var id: StrokeCategory { category }
}

/// How close approach shots finish, by starting distance.
public struct ProximityBand: Sendable, Equatable, Identifiable {
    public let label: String
    public let shots: Int
    /// Median distance from the pin afterward, feet.
    public let medianFeet: Double
    public let greenShare: Double
    public var id: String { label }
}

/// Strokes gained by one part of the game from one range of starting
/// distances: where in, say, approach play the strokes go.
public struct DistanceGain: Sendable, Equatable, Identifiable {
    public let category: StrokeCategory
    /// The range, as "100–150 yd" or "5–10 ft" for putts.
    public let label: String
    public let shots: Int
    /// Strokes gained in total over the holes analysed.
    public let strokes: Double
    /// Strokes gained per 18 holes analysed.
    public let per18: Double
    public var id: String { "\(category.rawValue) \(label)" }

    /// Strokes gained on an average shot from this range.
    public var perShot: Double { shots > 0 ? strokes / Double(shots) : 0 }
}

/// How first putts go, by length.
public struct PuttBand: Sendable, Equatable, Identifiable {
    public let label: String
    public let holes: Int
    public let averagePutts: Double
    public let oneShare: Double
    public let threeShare: Double
    public var id: String { label }
}

public struct ParTypeScore: Sendable, Equatable, Identifiable {
    public let par: Int
    public let holes: Int
    public let averageToPar: Double
    public var id: Int { par }
}

/// The handicap one part of the game plays to: the handicap of a golfer
/// who would typically gain nothing against you there. Below zero is a
/// plus handicap.
public struct CategoryHandicap: Sendable, Equatable, Identifiable {
    public let category: StrokeCategory
    public let handicap: Double
    public var id: StrokeCategory { category }
}

/// How hard a round's course played, from TrackMan's course handicap and
/// the handicap index it was worked out from.
public struct CourseDifficulty: Sendable, Equatable {
    /// TrackMan's 18-hole course handicap for the round's tees.
    public let courseHandicap: Double
    /// The handicap index going into the round.
    public let index: Double

    public init(courseHandicap: Double, index: Double) {
        self.courseHandicap = courseHandicap
        self.index = index
    }

    /// Strokes a golfer's typical round runs over their handicap: the
    /// index is the best 8 of the last 20 differentials, so an everyday
    /// round is about 3 strokes worse (USGA).
    public static let typicalRoundAllowance = 3.0

    /// Strokes per hole this course plays harder than its length alone
    /// says, for the golfer of `index`: what that golfer typically scores
    /// here (par plus course handicap plus the allowance) less what the
    /// yardage tables expect of them. Nil without a hole to read.
    func strokesPerHole(_ holes: [Scorecard.Hole]) -> Double? {
        let played = holes.compactMap { hole -> (par: Int, meters: Double)? in
            guard let par = hole.par, let meters = hole.distance, meters > 0,
                  let score = hole.grossScore, score > 0 else { return nil }
            return (par, meters)
        }
        guard !played.isEmpty else { return nil }
        let share = Double(played.count) / 18
        let typical = Double(played.map(\.par).reduce(0, +)) + (courseHandicap + Self.typicalRoundAllowance) * share
        let tables = played.map { StrokesBaseline.holeStart(par: $0.par, yards: Units.yards(fromMeters: $0.meters), handicap: index) }
            .reduce(0, +)
        return (typical - tables) / Double(played.count)
    }
}

/// Strokes gained turned into handicaps, which don't depend on the baseline.
public struct HandicapEquivalents: Sendable, Equatable {
    /// Parts of the game with enough shots to read.
    public var categories: [CategoryHandicap] = []
    /// From penalty strokes per 18 against what a typical golfer takes;
    /// nil with fewer than 9 holes or no penalty strokes.
    public var penalties: Double?
    /// The whole game, from the score against expected on the holes followed.
    public var total: Double?
    /// Whether the handicaps allow for how hard the courses played, from
    /// TrackMan's course handicaps. Without it they go by hole length alone
    /// and read high on hard courses.
    public var courseAdjusted = false

    /// The part of the game with the highest handicap.
    public var weakest: CategoryHandicap? { categories.max { $0.handicap < $1.handicap } }
    public var strongest: CategoryHandicap? { categories.min { $0.handicap < $1.handicap } }

    public func handicap(_ category: StrokeCategory) -> Double? {
        categories.first { $0.category == category }?.handicap
    }

    /// Plus 10 to 54, the highest handicap the World Handicap System allows.
    static func clamped(_ value: Double) -> Double { min(max(value, -10), 54) }
}

public struct StrokesReport: Sendable, Equatable {
    /// Whose game the strokes are measured against.
    public internal(set) var baseline: StrokesBaselineLevel = .tour
    /// The handicap each part of the game plays to.
    public internal(set) var handicaps = HandicapEquivalents()
    /// Strokes the courses of the holes followed play harder than their
    /// length says, for the golfer; 0 without course handicaps.
    var courseStrokes = 0.0
    var courseAdjusted = false
    /// Of `holes`, how many were measured from TrackMan's shot positions
    /// rather than estimated from how far each ball went.
    public internal(set) var measuredHoles = 0
    public let rounds: Int
    public let holes: Int
    /// Holes that had tracked shots, followed or not. More than `holes` when
    /// some couldn't be followed from tee to cup.
    public let holesWithShots: Int
    /// Why holes with shots were left out, most common first.
    public let skipped: [SkippedHoles]
    /// Lie names TrackMan sent that this reader doesn't recognize.
    public let unknownLies: [String]
    /// Shots whose finishing lie had to be guessed from the distance left.
    public let guessedLies: Int
    public let categories: [CategoryGain]
    /// Penalty strokes on the holes analysed: balls that finished in a
    /// penalty lie, plus a drop TrackMan didn't list when the tracked shots
    /// come up one stroke short of the score.
    public let penaltyStrokes: Int
    /// Strokes gained to penalties per 18: never positive, and 0 with none.
    /// The categories plus this add up to `totalPer18` exactly.
    public let penaltiesPer18: Double
    public let totalPer18: Double
    public let proximity: [ProximityBand]
    public let putting: [PuttBand]
    public let threePutts: Int
    public let puttingHoles: Int
    /// Missed greens where the hole was still saved for par or better.
    public let scrambles: Int
    public let scrambleChances: Int
    public let parTypes: [ParTypeScore]
    /// Strokes gained by part of the game and starting distance, in the
    /// order of `StrokeCategory.allCases`, nearest range last within each.
    /// Only ranges with shots. The ranges of a part add up to its total.
    public let distances: [DistanceGain]

    public func distances(_ category: StrokeCategory) -> [DistanceGain] {
        distances.filter { $0.category == category }
    }

    public var weakest: CategoryGain? { categories.filter { $0.shots > 0 }.min { $0.per18 < $1.per18 } }
    public var strongest: CategoryGain? { categories.filter { $0.shots > 0 }.max { $0.per18 < $1.per18 } }
    public var scrambleShare: Double? { scrambleChances > 0 ? Double(scrambles) / Double(scrambleChances) : nil }
    public var threePuttShare: Double? { puttingHoles > 0 ? Double(threePutts) / Double(puttingHoles) : nil }
}

public enum StrokesGained {
    static let feetPerYard = 3.0

    /// One stroke with where it started and finished (yards to the pin).
    struct Step {
        let category: StrokeCategory
        let gained: Double
        let startYards: Double
        let endYards: Double?
        let endLie: Lie?
    }

    /// How a hole was read: its strokes and penalty strokes, or why it
    /// couldn't be followed.
    enum Followed {
        case followed(steps: [Step], penalties: Int, firstPuttFeet: Double?, putts: Int?, guessedLies: Int)
        case skipped(SkipReason, unknownLies: [String])
    }

    /// The strokes of one hole, or nil when TrackMan did not record enough
    /// to follow the ball from tee to cup.
    static func steps(for hole: Scorecard.Hole) -> (steps: [Step], firstPuttFeet: Double?, putts: Int?)? {
        if case let .followed(steps, _, feet, putts, _) = follow(hole) { return (steps, feet, putts) }
        return nil
    }

    static func isPutter(_ club: String?) -> Bool { club?.lowercased().contains("putt") ?? false }

    static func follow(_ hole: Scorecard.Hole, handicap: Double = StrokesBaseline.tourHandicap) -> Followed {
        guard let lengthMeters = hole.distance, lengthMeters > 0 else { return .skipped(.noLength, unknownLies: []) }
        guard let par = hole.par, let score = hole.grossScore, score > 0 else { return .skipped(.noScore, unknownLies: []) }
        let shots = (hole.shots ?? []).sorted { ($0.shotNumber ?? 0) < ($1.shotNumber ?? 0) }
        guard !shots.isEmpty else { return .skipped(.noShots, unknownLies: []) }

        // Lie names this reader doesn't know, so the card can show them.
        var unknown: [String] = []
        func lie(_ raw: String?) -> Lie? {
            let parsed = Lie(trackMan: raw)
            if parsed == nil, let raw, !raw.isEmpty, !Lie.isHoled(raw) { unknown.append(raw) }
            return parsed
        }

        let finishes = PinDistances.finishes(shots, holeMeters: lengthMeters, score: score, pin: hole.pinPosition)
        // A tracked swing. Its strokes gained waits until the next start is
        // known, so the swings of a hole add up exactly to the score: each one
        // is worth what it started from less what the next is played from.
        struct Swing {
            let category: StrokeCategory
            let startYards: Double
            let startExpected: Double
            let endYards: Double?
            let endLie: Lie?
        }
        var swings: [Swing] = []
        var startYards = Units.yards(fromMeters: lengthMeters)
        var startLie = Lie.tee
        var firstPuttFeet: Double?
        var holed = false
        var guessed = 0
        // Penalty strokes: balls that finished in a penalty lie, and gaps in
        // TrackMan's shot numbers (it numbers a penalty but lists no shot).
        let numbers = shots.compactMap(\.shotNumber)
        var penalties = numbers.count == shots.count ? max(0, (numbers.max() ?? 0) - shots.count) : 0

        for (index, shot) in shots.enumerated() {
            if index > 0 {
                // A penalty "launch lie" is the drop, played like rough; the
                // stroke itself is counted once, from where the ball finished.
                if let launch = lie(shot.launchLie) { startLie = launch == .penalty ? .rough : launch }
                else if isPutter(shot.club) { startLie = .green }
                // A second ball off the tee has the whole hole to play. In a
                // straight line a dogleg would look shorter.
                if startLie == .tee { startYards = Units.yards(fromMeters: lengthMeters) }
            }
            let isLast = index == shots.count - 1
            let next = index + 1 < shots.count ? shots[index + 1] : nil
            let endMeters = finishes[index]
            let finalLie = lie(shot.finalLie)
            let finishedInCup = (endMeters.map { $0 < 0.1 } ?? false) || Lie.isHoled(shot.finalLie)

            let category: StrokeCategory
            if startLie == .green { category = .putting }
            else if startLie == .tee && par >= 4 { category = .driving }
            else if startYards <= StrokeCategory.shortGameYards { category = .shortGame }
            else { category = .approach }
            if category == .putting && firstPuttFeet == nil { firstPuttFeet = startYards * feetPerYard }
            // A putt from further than this means the distances are misread;
            // counting it would make putting look better than a tour pro's.
            if category == .putting && startYards > PinDistances.maxPuttYards {
                return .skipped(.puttTooLong, unknownLies: unknown)
            }

            let start = startLie == .tee && par == 3
                ? StrokesBaseline.expected(.fairway, yards: startYards, handicap: handicap)
                : StrokesBaseline.expected(startLie, yards: startYards, handicap: handicap)
            // The stroke that completes the score went in, whatever distance
            // is reported for it.
            if finishedInCup || (isLast && swings.count + 1 + penalties == score) {
                swings.append(Swing(category: category, startYards: startYards, startExpected: start, endYards: 0, endLie: nil))
                holed = true
                break
            }
            guard let endMeters else { return .skipped(.missingDistance, unknownLies: unknown) }
            let endYards = Units.yards(fromMeters: endMeters)

            // Where it stopped: its own final lie, else the next shot's launch
            // lie, else a putter next means the green; failing all of those,
            // read it from the distance left.
            var endLie = finalLie ?? next.flatMap { Lie(trackMan: $0.launchLie) }
            if endLie == nil, let next, isPutter(next.club) { endLie = .green }
            if endLie == nil {
                guessed += 1
                endLie = endYards <= 10 ? .green : .fairway
            }
            let landed = endLie ?? .fairway

            swings.append(Swing(category: category, startYards: startYards, startExpected: start, endYards: endYards, endLie: landed))
            if landed == .penalty { penalties += 1 }
            startYards = endYards
            startLie = landed == .penalty ? .rough : landed
        }

        var putts = swings.filter { $0.category == .putting }.count
        // Expected strokes left after the last tracked swing.
        var tailExpected = 0.0
        var tail: [Step] = []
        // Putts the scorecard has that no tracked shot accounts for, played
        // from where the holing stroke started.
        var extraPutts = 0
        if holed {
            // Strokes the tracked shots don't account for. TrackMan often
            // lists only the holing putt, so first they're the putts the
            // scorecard counts; then one more is a penalty drop it didn't
            // list; more than that is missing shots, which would read as big
            // "penalties".
            var gap = score - swings.count - penalties
            if gap > 0, let counted = hole.putts {
                extraPutts = min(gap, max(0, counted - putts))
                gap -= extraPutts
                putts += extraPutts
            }
            guard (0...1).contains(gap) else { return .skipped(.doesNotAddUp, unknownLies: unknown) }
            penalties += gap
        } else {
            // The ball is on the green and the rest is score only: putts
            // entered as a count, or a conceded putt (a gimme) after tracked
            // ones. Either way the score says how many strokes are left.
            let remaining = score - swings.count - penalties
            guard startLie == .green || startYards <= 10 else { return .skipped(.offGreen, unknownLies: unknown) }
            guard startYards <= PinDistances.maxPuttYards else { return .skipped(.puttTooLong, unknownLies: unknown) }
            guard (1...6).contains(remaining) else { return .skipped(.doesNotAddUp, unknownLies: unknown) }
            if firstPuttFeet == nil { firstPuttFeet = startYards * feetPerYard }
            putts += remaining
            tailExpected = StrokesBaseline.expected(.green, yards: startYards, handicap: handicap)
            tail = [Step(category: .putting, gained: tailExpected - Double(remaining), startYards: startYards, endYards: 0, endLie: nil)]
        }
        let steps = swings.indices.map { index -> Step in
            let swing = swings[index]
            let next = index + 1 < swings.count ? swings[index + 1].startExpected : tailExpected
            let strokes = 1 + (index == swings.count - 1 ? extraPutts : 0)
            return Step(category: swing.category, gained: swing.startExpected - next - Double(strokes),
                        startYards: swing.startYards, endYards: swing.endYards, endLie: swing.endLie)
        } + tail
        return .followed(steps: steps, penalties: penalties, firstPuttFeet: firstPuttFeet,
                         putts: putts > 0 ? putts : hole.putts, guessedLies: guessed)
    }

    /// Strokes gained against a baseline (a tour pro unless another is
    /// given) plus supporting stats and the handicap each part of the game
    /// plays to, for a set of rounds (each a list of holes).
    ///
    /// `courses` lines up with `rounds`: how hard each round's course
    /// played. Given, the handicaps allow for it; strokes gained doesn't.
    public static func analyze(_ rounds: [[Scorecard.Hole]], against baseline: StrokesBaselineLevel = .tour,
                               courses: [CourseDifficulty?] = []) -> StrokesReport {
        let tour = report(rounds, handicap: StrokesBaseline.tourHandicap, courses: courses)
        let reference = report(rounds, handicap: StrokesBaseline.referenceHandicap)
        var result = baseline == .tour ? tour : report(rounds, handicap: baseline.handicap)
        result.baseline = baseline
        result.handicaps = handicaps(tour: tour, reference: reference)
        return result
    }

    /// The handicap each part of the game plays to. Strokes gained is linear
    /// in the baseline's level, so from the tour and reference baselines the
    /// handicap that would make each one zero follows exactly.
    ///
    /// With course handicaps, the strokes a course plays harder than its
    /// length come back off the score before solving. Shared out between
    /// the parts of the game in proportion to how much each grows with
    /// handicap, they move every part, and the whole, by the same amount.
    static func handicaps(tour: StrokesReport, reference: StrokesReport) -> HandicapEquivalents {
        let totalSlope = reference.totalPer18 - tour.totalPer18
        let shift = tour.courseAdjusted && tour.holes > 0 && totalSlope > 0
            ? (StrokesBaseline.referenceHandicap - StrokesBaseline.tourHandicap)
                * tour.courseStrokes * 18 / Double(tour.holes) / totalSlope
            : 0
        func solve(_ atTour: Double, _ atReference: Double, shots: Int) -> Double? {
            let slope = atReference - atTour
            // Too little to go on: a handful of tap-ins, say.
            guard shots > 0, slope > 0.01 * Double(shots) else { return nil }
            return HandicapEquivalents.clamped(StrokesBaseline.handicap(level: -atTour / slope) - shift)
        }
        let categories = zip(tour.categories, reference.categories).compactMap { pair -> CategoryHandicap? in
            let (low, high) = pair
            return solve(low.strokes, high.strokes, shots: low.shots).map { CategoryHandicap(category: low.category, handicap: $0) }
        }
        let total = tour.holes > 0
            ? solve(tour.totalPer18, reference.totalPer18, shots: tour.holes)
            : nil
        let penalties = tour.holes >= 9 && tour.penaltyStrokes > 0
            ? HandicapEquivalents.clamped(StrokesBaseline.handicap(penaltiesPer18: Double(tour.penaltyStrokes) * 18 / Double(tour.holes)))
            : nil
        return HandicapEquivalents(categories: categories, penalties: penalties, total: total,
                                   courseAdjusted: tour.courseAdjusted)
    }

    static func report(_ rounds: [[Scorecard.Hole]], handicap: Double, courses: [CourseDifficulty?] = []) -> StrokesReport {
        var courseStrokes = 0.0
        var courseAdjusted = false
        var byCategory: [StrokeCategory: (strokes: Double, shots: Int)] = [:]
        var holesCounted = 0
        var holesWithShots = 0
        var measuredHoles = 0
        var skipCounts: [SkipReason: Int] = [:]
        var unknownLies: [String: Int] = [:]
        var guessedLies = 0
        var penaltyStrokes = 0
        var roundsCounted = 0
        var totalGained = 0.0
        var approachEnds: [String: [(feet: Double, green: Bool)]] = [:]
        var putts: [String: [Int]] = [:]
        var threePutts = 0, puttingHoles = 0, scrambles = 0, scrambleChances = 0
        var parType: [Int: [Int]] = [:]
        var byDistance: [String: (strokes: Double, shots: Int)] = [:]

        for (roundIndex, holes) in rounds.enumerated() {
            var countedHere = false
            let course = roundIndex < courses.count ? courses[roundIndex] : nil
            let coursePerHole = course?.strokesPerHole(holes)
            for hole in holes {
                if let par = hole.par, let score = hole.grossScore, score > 0 {
                    parType[par, default: []].append(score - par)
                    if let made = hole.putts, made > 0 {
                        puttingHoles += 1
                        if made >= 3 { threePutts += 1 }
                    }
                    if hole.greenInRegulation == false {
                        scrambleChances += 1
                        if score <= par { scrambles += 1 }
                    }
                }
                if !(hole.shots ?? []).isEmpty { holesWithShots += 1 }
                let followed = follow(hole, handicap: handicap)
                if case let .skipped(reason, unknown) = followed, reason != .noShots {
                    skipCounts[reason, default: 0] += 1
                    for name in unknown { unknownLies[name, default: 0] += 1 }
                }
                guard case let .followed(steps, holePenalties, firstPuttFeet, holePutts, guessed) = followed,
                      let par = hole.par, let score = hole.grossScore, let length = hole.distance else { continue }
                guessedLies += guessed
                penaltyStrokes += holePenalties
                let result = (steps: steps, firstPuttFeet: firstPuttFeet, putts: holePutts)
                countedHere = true
                holesCounted += 1
                let ordered = (hole.shots ?? []).sorted { ($0.shotNumber ?? 0) < ($1.shotNumber ?? 0) }
                if PinDistances.measured(ordered, holeMeters: length, pin: hole.pinPosition) != nil { measuredHoles += 1 }
                let teeYards = Units.yards(fromMeters: length)
                let holeStart = StrokesBaseline.holeStart(par: par, yards: teeYards, handicap: handicap)
                totalGained += holeStart - Double(score)
                if let coursePerHole {
                    courseStrokes += coursePerHole
                    courseAdjusted = true
                }
                for step in result.steps {
                    byCategory[step.category, default: (0, 0)].strokes += step.gained
                    byCategory[step.category, default: (0, 0)].shots += 1
                    let band = distanceBand(step.category, yards: step.startYards)
                    byDistance["\(step.category.rawValue) \(band)", default: (0, 0)].strokes += step.gained
                    byDistance["\(step.category.rawValue) \(band)", default: (0, 0)].shots += 1
                    if step.category == .approach, let end = step.endYards {
                        approachEnds[approachBand(step.startYards), default: []].append((end * feetPerYard, step.endLie == .green || end == 0))
                    }
                }
                if let feet = result.firstPuttFeet, let count = result.putts {
                    putts[puttBand(feet), default: []].append(count)
                }
            }
            if countedHere { roundsCounted += 1 }
        }

        let scale = holesCounted > 0 ? 18 / Double(holesCounted) : 0
        let categories = StrokeCategory.allCases.map { category -> CategoryGain in
            let value = byCategory[category] ?? (0, 0)
            return CategoryGain(category: category, strokes: value.strokes, shots: value.shots, per18: value.strokes * scale)
        }

        let distances = StrokeCategory.allCases.flatMap { category in
            distanceBands(category).compactMap { label -> DistanceGain? in
                guard let value = byDistance["\(category.rawValue) \(label)"], value.shots > 0 else { return nil }
                return DistanceGain(category: category, label: label, shots: value.shots,
                                    strokes: value.strokes, per18: value.strokes * scale)
            }
        }

        let proximity = approachBands.compactMap { label -> ProximityBand? in
            guard let ends = approachEnds[label], !ends.isEmpty else { return nil }
            return ProximityBand(label: label, shots: ends.count,
                                 medianFeet: Analysis.percentile(ends.map(\.feet).sorted(), 0.5),
                                 greenShare: Double(ends.filter(\.green).count) / Double(ends.count))
        }
        let putting = puttBands.compactMap { label -> PuttBand? in
            guard let counts = putts[label], !counts.isEmpty else { return nil }
            let n = Double(counts.count)
            return PuttBand(label: label, holes: counts.count,
                            averagePutts: Double(counts.reduce(0, +)) / n,
                            oneShare: Double(counts.filter { $0 <= 1 }.count) / n,
                            threeShare: Double(counts.filter { $0 >= 3 }.count) / n)
        }
        let parTypes = parType.keys.sorted().map { par in
            let values = parType[par] ?? []
            return ParTypeScore(par: par, holes: values.count, averageToPar: Double(values.reduce(0, +)) / Double(max(values.count, 1)))
        }

        var result = StrokesReport(
            rounds: roundsCounted, holes: holesCounted, holesWithShots: holesWithShots,
            skipped: skipCounts.sorted { ($0.value, $1.key.rawValue) > ($1.value, $0.key.rawValue) }.map { SkippedHoles(reason: $0.key, holes: $0.value) },
            unknownLies: unknownLies.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key),
            guessedLies: guessedLies,
            categories: categories,
            penaltyStrokes: penaltyStrokes, penaltiesPer18: -Double(penaltyStrokes) * scale,
            totalPer18: totalGained * scale,
            proximity: proximity, putting: putting,
            threePutts: threePutts, puttingHoles: puttingHoles,
            scrambles: scrambles, scrambleChances: scrambleChances, parTypes: parTypes,
            distances: distances
        )
        result.courseStrokes = courseStrokes
        result.measuredHoles = measuredHoles
        result.courseAdjusted = courseAdjusted
        return result
    }

    static let approachBands = ["50–100 yd", "100–150 yd", "150–200 yd", "200+ yd"]
    static func approachBand(_ yards: Double) -> String {
        switch yards {
        case ..<100: return approachBands[0]
        case ..<150: return approachBands[1]
        case ..<200: return approachBands[2]
        default: return approachBands[3]
        }
    }

    /// The starting distance ranges each part of the game is broken into,
    /// furthest first.
    static func distanceBands(_ category: StrokeCategory) -> [String] {
        switch category {
        case .driving: return drivingBands
        case .approach: return approachBands.reversed()
        case .shortGame: return shortGameBands
        case .putting: return puttBands.reversed()
        }
    }

    static func distanceBand(_ category: StrokeCategory, yards: Double) -> String {
        switch category {
        case .driving: return drivingBand(yards)
        case .approach: return approachBand(yards)
        case .shortGame: return shortGameBand(yards)
        case .putting: return puttBand(yards * feetPerYard)
        }
    }

    /// Tee shots by hole length.
    static let drivingBands = ["500+ yd", "425–500 yd", "350–425 yd", "Under 350 yd"]
    static func drivingBand(_ yards: Double) -> String {
        switch yards {
        case ..<350: return drivingBands[3]
        case ..<425: return drivingBands[2]
        case ..<500: return drivingBands[1]
        default: return drivingBands[0]
        }
    }

    static let shortGameBands = ["30–50 yd", "20–30 yd", "10–20 yd", "Under 10 yd"]
    static func shortGameBand(_ yards: Double) -> String {
        switch yards {
        case ..<10: return shortGameBands[3]
        case ..<20: return shortGameBands[2]
        case ..<30: return shortGameBands[1]
        default: return shortGameBands[0]
        }
    }

    static let puttBands = ["Under 5 ft", "5–10 ft", "10–20 ft", "20–40 ft", "40+ ft"]
    static func puttBand(_ feet: Double) -> String {
        switch feet {
        case ..<5: return puttBands[0]
        case ..<10: return puttBands[1]
        case ..<20: return puttBands[2]
        case ..<40: return puttBands[3]
        default: return puttBands[4]
        }
    }
}
