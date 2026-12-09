import Foundation

/// One moment of a ball's flight. Meters and seconds: `x` is downrange,
/// `y` is right of the target line (negative is left), `z` is height.
public struct FlightPoint: Sendable, Equatable {
    public let time: Double
    public let x: Double
    public let y: Double
    public let z: Double

    public init(time: Double, x: Double, y: Double, z: Double) {
        self.time = time
        self.x = x
        self.y = y
        self.z = z
    }
}

/// What TrackMan measured on a shot, in its own units (m/s, degrees, rpm,
/// meters). Anything can be missing; the flight is built from what is there.
public struct BallFlightInput: Sendable, Equatable {
    public var ballSpeed: Double?
    public var launchAngle: Double?
    public var launchDirection: Double?
    public var spinRate: Double?
    public var spinAxis: Double?
    public var carry: Double?
    public var carrySide: Double?
    public var curve: Double?
    public var maxHeight: Double?
    public var total: Double?
    public var totalSide: Double?

    public init(ballSpeed: Double? = nil, launchAngle: Double? = nil, launchDirection: Double? = nil,
                spinRate: Double? = nil, spinAxis: Double? = nil, carry: Double? = nil, carrySide: Double? = nil,
                curve: Double? = nil, maxHeight: Double? = nil, total: Double? = nil, totalSide: Double? = nil) {
        self.ballSpeed = ballSpeed
        self.launchAngle = launchAngle
        self.launchDirection = launchDirection
        self.spinRate = spinRate
        self.spinAxis = spinAxis
        self.carry = carry
        self.carrySide = carrySide
        self.curve = curve
        self.maxHeight = maxHeight
        self.total = total
        self.totalSide = totalSide
    }

    /// The same numbers from a deep-dive shot record.
    public init(record: ShotRecord) {
        self.init(ballSpeed: record.values[.ballSpeed], launchAngle: record.values[.launchAngle],
                  launchDirection: record.values[.launchDirection], spinRate: record.values[.spinRate],
                  spinAxis: record.values[.spinAxis], carry: record.values[.carry], carrySide: record.values[.carrySide],
                  curve: record.values[.curve], maxHeight: record.values[.maxHeight],
                  total: record.values[.total], totalSide: record.values[.totalSide])
    }
}

/// A ball's whole path: the flight, then the roll out to where it stopped.
public struct BallFlightPath: Sendable, Equatable {
    /// Flight points, then roll points, in time order. Starts at the tee.
    public let points: [FlightPoint]
    /// Index of the point where the ball lands.
    public let landingIndex: Int

    public var landing: FlightPoint { points[landingIndex] }
    public var finish: FlightPoint { points[points.count - 1] }
    public var duration: Double { finish.time }
    public var apex: FlightPoint { points[0...landingIndex].max { $0.z < $1.z } ?? points[0] }
    public var hasRoll: Bool { landingIndex < points.count - 1 }

    /// Farthest the ball gets left and right of the target line, meters.
    public var lateralExtent: (left: Double, right: Double) {
        let ys = points.map(\.y)
        return (min(0, ys.min() ?? 0), max(0, ys.max() ?? 0))
    }

    /// Where the ball is `time` seconds after impact, interpolated between
    /// points. Before impact it is on the tee; after it stops it stays put.
    public func position(at time: Double) -> FlightPoint {
        guard time > 0 else { return points[0] }
        guard time < duration else { return finish }
        var low = 0, high = points.count - 1
        while high - low > 1 {
            let mid = (low + high) / 2
            if points[mid].time <= time { low = mid } else { high = mid }
        }
        let a = points[low], b = points[high]
        let span = b.time - a.time
        let f = span > 0 ? (time - a.time) / span : 0
        return FlightPoint(time: time, x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f, z: a.z + (b.z - a.z) * f)
    }

    /// The points up to `time`, ending exactly at the ball, for drawing a trail.
    public func trail(until time: Double) -> [FlightPoint] {
        var trail = points.filter { $0.time < time }
        trail.append(position(at: time))
        return trail
    }
}

/// Simulates a golf ball's flight from launch conditions, then fits the
/// result to what TrackMan measured, so the drawn shot lands exactly where
/// TrackMan says it did (carry, side, height) while keeping a believable
/// shape in between.
///
/// The model is a point mass with drag and Magnus lift. Spin axis tilts
/// the lift sideways: positive axis curves the ball right, as in TrackMan.
public enum BallFlight {
    static let airDensity = 1.2        // kg/m^3
    static let ballMass = 0.04593      // kg
    static let ballRadius = 0.02134    // m
    static let gravity = 9.81
    /// Seconds for spin to fall by a factor of e.
    static let spinDecay = 20.0
    static let step = 0.01

    /// Builds the path, or nil when there is nothing to fly: no ball speed
    /// and no carry, or a carry too short to draw (a putt or a chip that
    /// barely got airborne).
    public static func path(for input: BallFlightInput) -> BallFlightPath? {
        let measured = [input.ballSpeed, input.launchAngle, input.launchDirection, input.spinRate, input.spinAxis,
                        input.carry, input.carrySide, input.curve, input.maxHeight, input.total, input.totalSide]
        guard measured.allSatisfy({ $0?.isFinite ?? true }) else { return nil }
        if let carry = input.carry, carry < 1 { return nil }
        guard input.ballSpeed != nil || input.carry != nil else { return nil }

        let speed = input.ballSpeed ?? estimatedSpeed(carry: input.carry ?? 0)
        guard speed > 1 else { return nil }
        let raw = simulate(speed: speed,
                           launch: input.launchAngle ?? 14,
                           direction: input.launchDirection ?? 0,
                           spinRPM: input.spinRate ?? 4_000,
                           axis: input.spinAxis ?? 0)
        guard let rawLanding = raw.last, rawLanding.x > 0.5 else { return nil }
        let rawApex = raw.map(\.z).max() ?? 0

        // Stretch downrange to the measured carry, and height to the
        // measured apex (or by the same factor, to keep the launch angle).
        let sx = input.carry.map { $0 / rawLanding.x } ?? 1
        let sz = input.maxHeight.flatMap { rawApex > 0 ? $0 / rawApex : nil } ?? sx
        let landingX = rawLanding.x * sx

        func lateral(_ p: FlightPoint) -> Double {
            let u = landingX > 0 ? (p.x * sx) / landingX : 0
            switch (input.carrySide, input.curve, input.spinAxis) {
            case let (side?, curve?, nil):
                // No spin axis: start on the launch line and bend by the curve.
                return (side - curve) * u + curve * u * u
            case let (side?, _, _):
                // Keep the simulated shape and bend the end onto the measured side.
                return p.y * sx + (side - rawLanding.y * sx) * u * u
            default:
                return p.y * sx
            }
        }

        var points = raw.map { FlightPoint(time: $0.time, x: $0.x * sx, y: lateral($0), z: $0.z * sz) }
        let landingIndex = points.count - 1
        points += roll(from: points[landingIndex], input: input, landingSpeed: landingSpeed(raw) * sx)
        // A path with a NaN or infinite point can't be drawn or labeled
        // (whole-number labels trap on it), so show "not enough data" instead.
        guard points.allSatisfy({ $0.time.isFinite && $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }) else { return nil }
        return BallFlightPath(points: points, landingIndex: landingIndex)
    }

    /// Rough ball speed for a carry, used only for the shape and timing
    /// when TrackMan has no ball speed.
    static func estimatedSpeed(carry: Double) -> Double {
        max(15, 22 + carry * 0.2)
    }

    /// The flight until the ball comes back to the ground.
    static func simulate(speed: Double, launch: Double, direction: Double, spinRPM: Double, axis: Double) -> [FlightPoint] {
        let la = launch * .pi / 180, dir = direction * .pi / 180, ax = axis * .pi / 180
        var vx = speed * cos(la) * cos(dir)
        var vy = speed * cos(la) * sin(dir)
        var vz = speed * sin(la)
        var px = 0.0, py = 0.0, pz = 0.0
        var omega = abs(spinRPM) * 2 * .pi / 60
        // Spin axis unit vector: backspin about -y, tilted so a positive
        // axis pushes the ball right.
        let wy = -cos(ax), wz = sin(ax)
        let area = Double.pi * ballRadius * ballRadius
        let k = 0.5 * airDensity * area / ballMass

        var t = 0.0
        var points = [FlightPoint(time: 0, x: 0, y: 0, z: 0)]
        while t < 20 {
            let s = (vx * vx + vy * vy + vz * vz).squareRoot()
            guard s > 0.01 else { break }
            let ratio = ballRadius * omega / s
            let cd = 0.19 + 0.35 * ratio
            let cl = ratio > 0 ? 0.42 * ratio.squareRoot() : 0
            // Lift acts along spin x velocity (spin has no x part).
            let cx = wy * vz - wz * vy
            let cy = wz * vx
            let cz = -wy * vx
            let crossLength = (cx * cx + cy * cy + cz * cz).squareRoot()
            let lift = crossLength > 0 ? k * cl * s * s / crossLength : 0
            let drag = k * cd * s
            vx += (lift * cx - drag * vx) * step
            vy += (lift * cy - drag * vy) * step
            vz += (lift * cz - drag * vz - gravity) * step
            let nx = px + vx * step, ny = py + vy * step, nz = pz + vz * step
            t += step
            if nz < 0 {
                // Land exactly on the ground between the last two steps.
                let f = pz / (pz - nz)
                points.append(FlightPoint(time: t - step + step * f,
                                          x: px + (nx - px) * f,
                                          y: py + (ny - py) * f,
                                          z: 0))
                break
            }
            px = nx
            py = ny
            pz = nz
            points.append(FlightPoint(time: t, x: px, y: py, z: pz))
            omega *= exp(-step / spinDecay)
        }
        return points
    }

    /// Horizontal speed over the last stretch of flight, m/s.
    static func landingSpeed(_ raw: [FlightPoint]) -> Double {
        guard raw.count >= 3 else { return 10 }
        let a = raw[raw.count - 3], b = raw[raw.count - 1]
        let dt = b.time - a.time
        guard dt > 0 else { return 10 }
        return ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot() / dt
    }

    /// From landing to where TrackMan says the ball stopped, slowing evenly.
    static func roll(from landing: FlightPoint, input: BallFlightInput, landingSpeed: Double) -> [FlightPoint] {
        guard let total = input.total, let carry = input.carry, total - carry > 0.5 else { return [] }
        let endY = input.totalSide ?? (carry > 0 ? landing.y * total / carry : landing.y)
        let dx = total - landing.x, dy = endY - landing.y
        let distance = (dx * dx + dy * dy).squareRoot()
        guard distance > 0.1 else { return [] }
        // The ball keeps a fraction of its speed after the first bounce.
        let startSpeed = max(2, landingSpeed * 0.35)
        let duration = min(5, max(0.6, 2 * distance / startSpeed))
        let samples = 30
        return (1...samples).map { i in
            let f = Double(i) / Double(samples)
            let travelled = 1 - (1 - f) * (1 - f)
            return FlightPoint(time: landing.time + duration * f,
                               x: landing.x + dx * travelled,
                               y: landing.y + dy * travelled,
                               z: 0)
        }
    }
}
