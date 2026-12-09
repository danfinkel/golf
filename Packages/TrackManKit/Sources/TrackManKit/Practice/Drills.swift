import Foundation

/// A measurable goal for one shot, in display units (yards, mph, degrees,
/// rpm, mm), as `ShotMetric` shows them.
///
/// - `window`: within `tolerance` of `value`, e.g. carry 150 ±5 yd.
/// - `atLeast` / `atMost`: one-sided, e.g. club speed at least 100 mph.
public struct DrillTarget: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case window, atLeast, atMost

        public var label: String {
            switch self {
            case .window: return "Within ±"
            case .atLeast: return "At least"
            case .atMost: return "At most"
            }
        }
    }

    public var metric: ShotMetric
    public var kind: Kind
    public var value: Double
    /// Only used by `window`.
    public var tolerance: Double

    public init(metric: ShotMetric, kind: Kind = .window, value: Double, tolerance: Double = 0) {
        self.metric = metric
        self.kind = kind
        self.value = value
        self.tolerance = tolerance
    }

    public static func window(_ metric: ShotMetric, _ value: Double, plusMinus tolerance: Double) -> DrillTarget {
        DrillTarget(metric: metric, kind: .window, value: value, tolerance: tolerance)
    }

    public static func atLeast(_ metric: ShotMetric, _ value: Double) -> DrillTarget {
        DrillTarget(metric: metric, kind: .atLeast, value: value)
    }

    public static func atMost(_ metric: ShotMetric, _ value: Double) -> DrillTarget {
        DrillTarget(metric: metric, kind: .atMost, value: value)
    }

    /// Where a measured value falls against the target.
    public enum Outcome: Equatable, Sendable {
        case hit, under, over
    }

    /// Nil when the shot didn't measure this metric.
    public func outcome(_ shot: ShotRecord) -> Outcome? {
        shot.value(metric).map(outcome(displayValue:))
    }

    public func outcome(displayValue v: Double) -> Outcome {
        // A hair of slack so a value shown as "155" on a 150 ±5 target hits.
        let epsilon = 1e-9
        switch kind {
        case .window:
            if v < value - tolerance - epsilon { return .under }
            if v > value + tolerance + epsilon { return .over }
            return .hit
        case .atLeast:
            return v >= value - epsilon ? .hit : .under
        case .atMost:
            return v <= value + epsilon ? .hit : .over
        }
    }

    /// "Carry 150 ±5 yd", "Club speed ≥ 100 mph", "Face to path 0 ±2°".
    public var label: String {
        let number = { (v: Double) in v.formatted(.number.precision(.fractionLength(0...metric.precision))) }
        let unit = metric.unit.isEmpty ? "" : (metric.unit == "°" ? "°" : " \(metric.unit)")
        switch kind {
        case .window: return "\(metric.label) \(number(value)) ±\(number(tolerance))\(unit)"
        case .atLeast: return "\(metric.label) ≥ \(number(value))\(unit)"
        case .atMost: return "\(metric.label) ≤ \(number(value))\(unit)"
        }
    }

    /// Words for a miss below and above the target, e.g. short and long.
    public var missWords: (under: String, over: String) {
        switch metric {
        case .carry, .total: return ("short", "long")
        case .carrySide, .totalSide, .launchDirection, .curve: return ("left", "right")
        case .faceToPath, .faceAngle: return ("closed", "open")
        case .clubPath: return ("out-to-in", "in-to-out")
        case .spinAxis: return ("draw spin", "fade spin")
        case .impactOffset: return ("heel", "toe")
        case .impactHeight, .launchAngle, .maxHeight, .attackAngle, .dynamicLoft: return ("low", "high")
        case .clubSpeed, .ballSpeed, .smashFactor, .spinRate: return ("low", "high")
        }
    }
}

/// One drill: a club, how many shots, and the goals every shot is graded on.
/// A shot hits when it meets all of the targets it was measured for.
public struct Drill: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    /// TrackMan's club id, e.g. "7Iron", "Driver", "PitchingWedge".
    public var club: String
    public var shotCount: Int
    public var targets: [DrillTarget]
    public var notes: String

    public init(id: UUID = UUID(), name: String, club: String, shotCount: Int, targets: [DrillTarget], notes: String = "") {
        self.id = id
        self.name = name
        self.club = club
        self.shotCount = shotCount
        self.targets = targets
        self.notes = notes
    }

    /// "10 × 7 Iron"
    public var summary: String { "\(shotCount) × \(ClubMetrics.label(club))" }

    /// The same drill with a fresh id, to put a copy in a routine.
    public func copy() -> Drill {
        var drill = self
        drill.id = UUID()
        return drill
    }
}

/// A reusable, ordered list of drills.
public struct RoutineTemplate: Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let blurb: String
    public let drills: [Drill]
}

/// Ready-made drills and routines. Numbers are typical for a mid-handicap
/// golfer; the drill editor offers the golfer's own medians to swap in.
public enum DrillLibrary {
    /// Clubs offered in the drill editor, in bag order, as TrackMan names them.
    public static let clubs = [
        "Driver", "3Wood", "5Wood", "7Wood", "2Hybrid", "3Hybrid", "4Hybrid", "5Hybrid",
        "3Iron", "4Iron", "5Iron", "6Iron", "7Iron", "8Iron", "9Iron",
        "PitchingWedge", "GapWedge", "SandWedge", "LobWedge",
    ]

    /// Sorts club ids in bag order; unknown clubs go last, by name.
    public static func bagOrder(_ a: String, _ b: String) -> Bool {
        let ia = clubs.firstIndex(of: a) ?? Int.max
        let ib = clubs.firstIndex(of: b) ?? Int.max
        return ia == ib ? a < b : ia < ib
    }

    public static let drills: [Drill] = [
        Drill(id: uuid(1), name: "Stock 7 iron", club: "7Iron", shotCount: 10,
              targets: [.window(.carry, 150, plusMinus: 5)],
              notes: "Same swing, same target. Set the carry to your own number."),
        Drill(id: uuid(2), name: "Face control", club: "7Iron", shotCount: 10,
              targets: [.window(.faceToPath, 0, plusMinus: 2)],
              notes: "Square the face to the path. Straight shots, not a shape."),
        Drill(id: uuid(3), name: "Fairway finder", club: "Driver", shotCount: 10,
              targets: [.window(.carrySide, 0, plusMinus: 15)],
              notes: "Pick a 30 yard fairway and keep the ball in it."),
        Drill(id: uuid(4), name: "Driver speed", club: "Driver", shotCount: 5,
              targets: [.atLeast(.clubSpeed, 100)],
              notes: "Full effort swings. Rest between them."),
        Drill(id: uuid(5), name: "Centered strike", club: "Driver", shotCount: 10,
              targets: [.atLeast(.smashFactor, 1.45)],
              notes: "Ball speed per club speed: find the middle of the face."),
        Drill(id: uuid(6), name: "Start line", club: "8Iron", shotCount: 10,
              targets: [.window(.launchDirection, 0, plusMinus: 2)],
              notes: "Start the ball at an intermediate target just ahead."),
        Drill(id: uuid(7), name: "In-to-out path", club: "7Iron", shotCount: 10,
              targets: [.window(.clubPath, 2, plusMinus: 2)],
              notes: "Swing out to right field for a draw path."),
        Drill(id: uuid(8), name: "Wedge 50", club: "SandWedge", shotCount: 5,
              targets: [.window(.carry, 50, plusMinus: 4)]),
        Drill(id: uuid(9), name: "Wedge 70", club: "SandWedge", shotCount: 5,
              targets: [.window(.carry, 70, plusMinus: 4)]),
        Drill(id: uuid(10), name: "Wedge 90", club: "PitchingWedge", shotCount: 5,
              targets: [.window(.carry, 90, plusMinus: 4)]),
        Drill(id: uuid(11), name: "Stock 7 iron, on line", club: "7Iron", shotCount: 10,
              targets: [.window(.carry, 150, plusMinus: 6), .window(.carrySide, 0, plusMinus: 8)],
              notes: "Distance and direction: both must be in."),
    ]

    public static let routines: [RoutineTemplate] = [
        RoutineTemplate(id: "wedge-ladder", name: "Wedge ladder",
                        blurb: "50, 70 and 90 yard carries, five balls each",
                        drills: [drills[7], drills[8], drills[9]]),
        RoutineTemplate(id: "full-bag", name: "Full bag check",
                        blurb: "Driver in the fairway, a stock 7 iron and a wedge",
                        drills: [drills[2], drills[0], drills[8]]),
        RoutineTemplate(id: "ball-striking", name: "Ball striking",
                        blurb: "Face control, start line and centered driver strikes",
                        drills: [drills[1], drills[5], drills[4]]),
    ]

    private static func uuid(_ n: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", n))!
    }
}
