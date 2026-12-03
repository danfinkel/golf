import Foundation

/// A point on a hole drawn as a straight line from tee to pin, in yards.
/// `x` is lateral (positive is right of the tee-to-pin line, as the golfer
/// looks at the hole), `y` is how far up the hole from the tee.
public struct HolePoint: Sendable, Equatable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    func distance(to other: HolePoint) -> Double {
        ((x - other.x) * (x - other.x) + (y - other.y) * (y - other.y)).squareRoot()
    }
}

/// One shot placed on the map.
public struct HoleMapShot: Sendable, Equatable, Identifiable {
    public let number: Int
    public let club: String?
    public let start: HolePoint
    public let end: HolePoint
    /// How far the ball went, yards (TrackMan's total, else carry).
    public let distanceYards: Double?
    /// How far offline the ball landed, yards; positive is right.
    public let sideYards: Double?
    /// Distance left to the pin after the shot, yards; 0 when holed.
    public let toPinYards: Double?
    public let startLie: Lie?
    public let endLie: Lie?
    public let holed: Bool
    public var id: Int { number }

    public var isPutt: Bool { startLie == .green }
}

/// A crude map of one hole: tee at (0, 0), pin at (0, length), and each
/// tracked shot as a segment between them. TrackMan does not send the
/// hole's shape, so doglegs are drawn straight; the useful read is how far
/// each shot went and how far it drifted left or right.
public struct HoleMapLayout: Sendable, Equatable {
    public let lengthYards: Double
    public let par: Int?
    public let shots: [HoleMapShot]
    /// Putts entered as a count rather than tracked shot by shot.
    public let untrackedPutts: Int

    public var pin: HolePoint { HolePoint(x: 0, y: lengthYards) }
    /// The widest any shot strayed from the center line, yards.
    public var maxLateralYards: Double {
        shots.flatMap { [abs($0.start.x), abs($0.end.x)] }.max() ?? 0
    }
    /// The furthest any shot went past the tee-to-pin length, yards.
    public var overshootYards: Double {
        max(0, (shots.map(\.end.y).max() ?? 0) - lengthYards)
    }
}

public enum HoleMap {
    /// Lays out a hole's shots, or nil when the hole has no length or shots.
    ///
    /// Each shot is aimed at the pin from where the last one finished, then
    /// pushed sideways by its carry side. When TrackMan reports how far from
    /// the pin the ball finished, the point is moved along its line to the
    /// pin so the remaining distance matches.
    public static func layout(for hole: Scorecard.Hole) -> HoleMapLayout? {
        guard let lengthMeters = hole.distance, lengthMeters > 0 else { return nil }
        let shots = (hole.shots ?? []).sorted { ($0.shotNumber ?? 0) < ($1.shotNumber ?? 0) }
        guard !shots.isEmpty else { return nil }

        let length = Units.yards(fromMeters: lengthMeters)
        let pin = HolePoint(x: 0, y: length)

        // Same reading of distanceFromPin as strokes gained: if the first
        // shot reports the whole hole length, every value is the shot's
        // start, so a shot's finish is the next shot's value.
        let reported = shots.map { $0.measurement?.distanceFromPin }
        let startsAtTee = shots.count > 1 && reported[0].map { abs($0 - lengthMeters) / lengthMeters < 0.05 } == true
        let finishes: [Double?] = startsAtTee ? Array(reported.dropFirst()) + [nil] : reported

        var position = HolePoint(x: 0, y: 0)
        var startLie: Lie? = .tee
        var placed: [HoleMapShot] = []

        for (index, shot) in shots.enumerated() {
            if index > 0, let lie = Lie(trackMan: shot.launchLie) { startLie = lie }
            let isLast = index == shots.count - 1
            let finalLie = shot.finalLie?.lowercased() ?? ""
            let toPinMeters = finishes[index]
            let travelled = (shot.measurement?.total ?? shot.total ?? shot.measurement?.carry).map(Units.yards(fromMeters:))
            let side = shot.measurement?.carrySide.map(Units.yards(fromMeters:))
            let holed = (toPinMeters.map { $0 < 0.05 } ?? false)
                || finalLie.contains("hole") || finalLie.contains("cup")
                || (isLast && toPinMeters == nil && hole.grossScore == shots.count)

            let end: HolePoint
            if holed {
                end = pin
            } else {
                end = finish(from: position, pin: pin, travelled: travelled, side: side,
                             toPin: toPinMeters.map(Units.yards(fromMeters:)))
            }
            placed.append(HoleMapShot(
                number: shot.shotNumber ?? index + 1,
                club: shot.club,
                start: position,
                end: end,
                distanceYards: travelled ?? (end == position ? nil : position.distance(to: end)),
                sideYards: side,
                toPinYards: holed ? 0 : toPinMeters.map(Units.yards(fromMeters:)),
                startLie: startLie,
                endLie: holed ? nil : Lie(trackMan: shot.finalLie),
                holed: holed
            ))
            position = end
            if let lie = Lie(trackMan: shot.finalLie) { startLie = lie == .penalty ? .rough : lie }
            if holed { break }
        }

        let trackedPutts = placed.filter(\.isPutt).count
        let untracked = trackedPutts == 0 && placed.last?.holed != true ? max(0, hole.putts ?? 0) : 0
        return HoleMapLayout(lengthYards: length, par: hole.par, shots: placed, untrackedPutts: untracked)
    }

    /// Where a shot from `start` finished, in hole coordinates.
    static func finish(from start: HolePoint, pin: HolePoint, travelled: Double?, side: Double?, toPin: Double?) -> HolePoint {
        let gap = start.distance(to: pin)
        // Unit vector toward the pin, and the one to its right.
        let forward = gap > 0.01 ? HolePoint(x: (pin.x - start.x) / gap, y: (pin.y - start.y) / gap) : HolePoint(x: 0, y: 1)
        let right = HolePoint(x: forward.y, y: -forward.x)

        var end: HolePoint?
        if let travelled, travelled > 0 {
            let lateral = max(-travelled, min(travelled, side ?? 0))
            let along = (travelled * travelled - lateral * lateral).squareRoot()
            end = HolePoint(x: start.x + forward.x * along + right.x * lateral,
                            y: start.y + forward.y * along + right.y * lateral)
        }

        guard let toPin else { return end ?? start }
        guard let guess = end else {
            // Only the distance left is known: straight at the pin.
            return HolePoint(x: pin.x - forward.x * toPin, y: pin.y - forward.y * toPin)
        }
        // Keep the side of the pin the ball went to, fix the distance.
        let offset = guess.distance(to: pin)
        guard offset > 0.01 else { return HolePoint(x: pin.x - forward.x * toPin, y: pin.y - forward.y * toPin) }
        let scale = toPin / offset
        return HolePoint(x: pin.x + (guess.x - pin.x) * scale, y: pin.y + (guess.y - pin.y) * scale)
    }
}
