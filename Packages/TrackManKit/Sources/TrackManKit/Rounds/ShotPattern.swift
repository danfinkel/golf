import Foundation

/// One practice shot as it would finish on a course, in yards: how far it
/// went toward the target and how far right (positive) or left it finished.
public struct PatternShot: Sendable, Equatable {
    public let distance: Double
    public let side: Double

    public init(distance: Double, side: Double) {
        self.distance = distance
        self.side = side
    }
}

/// Where one club's practice shots finish, for laying over a hole.
public struct ShotPattern: Sendable, Equatable, Identifiable {
    /// Fewer shots than this and a pattern says more about luck than the club.
    public static let minimumShots = 20
    /// The newest shots are enough; more only adds an older swing.
    static let maximumShots = 150
    static let recentDays = 90
    /// Swings under this share of the club's median distance are left out:
    /// on the range most of them are pitches and half swings.
    static let partialSwing = 0.6

    public let club: String
    public let shots: [PatternShot]
    public let medianDistance: Double
    /// All from the last 90 days; otherwise the latest `minimumShots`.
    public let isRecent: Bool
    public var id: String { club }
    public var label: String { ClubMetrics.label(club) }

    /// The pattern for `club`, or nil with fewer than `minimumShots` full
    /// swings that measured both distance and side.
    public static func make(club: String, from records: [ShotRecord], now: Date = Date()) -> ShotPattern? {
        let dated = fullSwings(club: club, from: records)
        guard dated.count >= minimumShots else { return nil }
        let since = now.addingTimeInterval(-Double(recentDays) * 86_400)
        let recent = dated.filter { $0.date >= since }
        let isRecent = recent.count >= minimumShots
        let shots = (isRecent ? Array(recent.prefix(maximumShots)) : Array(dated.prefix(minimumShots))).map(\.shot)
        return ShotPattern(club: club, shots: shots, medianDistance: median(shots.map(\.distance)), isRecent: isRecent)
    }

    /// How many shots count toward the club's pattern so far.
    public static func usableShots(club: String, in records: [ShotRecord]) -> Int {
        fullSwings(club: club, from: records).count
    }

    /// Newest first.
    private static func fullSwings(club: String, from records: [ShotRecord]) -> [(date: Date, shot: PatternShot)] {
        let measured = records.compactMap { record -> (date: Date, shot: PatternShot)? in
            guard record.club == club, let shot = PatternShot(record) else { return nil }
            return (record.date, shot)
        }
        let floor = median(measured.map(\.shot.distance)) * partialSwing
        return measured.filter { $0.shot.distance >= floor }.sorted { $0.date > $1.date }
    }

    static func median(_ values: [Double]) -> Double { Analysis.percentile(values.sorted(), 0.5) }
}

extension PatternShot {
    /// Where the ball stopped. When only the carry's side was measured, the
    /// ball is taken to roll on along the same line.
    init?(_ record: ShotRecord) {
        let carry = record.value(.carry)
        guard let distance = record.value(.total) ?? carry, distance.isFinite, distance > 0 else { return nil }
        let side: Double
        if let total = record.value(.totalSide) {
            side = total
        } else if let carrySide = record.value(.carrySide), let carry, carry > 0 {
            side = carrySide * distance / carry
        } else {
            return nil
        }
        guard side.isFinite else { return nil }
        self.init(distance: distance, side: side)
    }
}

/// A shot on a hole to lay patterns over: the tee shot, or the approach
/// from where it was played.
public struct PatternSpot: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable, CaseIterable { case tee, approach }

    public let kind: Kind
    public let start: HolePoint
    public let pin: HolePoint
    /// The club hit there in the round.
    public let playedClub: String?
    /// Aiming at the green rather than the fairway: approaches, and tee
    /// shots on par 3s.
    public let atGreen: Bool
    public var id: Kind { kind }

    public var toPin: Double { start.distance(to: pin) }
    /// How far left or right the aim can move, yards.
    public var maxAim: Int { atGreen ? 12 : 24 }

    /// Shots from closer than this are pitches and chips, which full swings
    /// from the range say nothing about. Strokes gained splits here too.
    static let shortestApproach = 50.0

    /// The spots on a played hole: the tee shot, then on par 4s and 5s the
    /// last long shot toward the green.
    public static func spots(on layout: HoleMapLayout) -> [PatternSpot] {
        let isPar3 = layout.par.map { $0 <= 3 } ?? (layout.lengthYards < 260)
        let first = layout.shots.first
        var spots = [PatternSpot(kind: .tee, start: HolePoint(x: 0, y: 0), pin: layout.pin,
                                 playedClub: first?.club, atGreen: isPar3)]
        if !isPar3, let shot = layout.shots.dropFirst().last(where: {
            !$0.isPutt && !BagMetrics.isPutter($0.club ?? "") && $0.start.distance(to: layout.pin) >= shortestApproach
        }) {
            spots.append(PatternSpot(kind: .approach, start: shot.start, pin: layout.pin,
                                     playedClub: shot.club, atGreen: true))
        }
        return spots
    }

    /// Clubs worth comparing here, longest first: off the tee the longest in
    /// the bag, toward a green those nearest the distance left. The club
    /// played is always one of them when it has a pattern.
    public func clubs(from patterns: [ShotPattern]) -> [ShotPattern] {
        let ranked = atGreen
            ? patterns.sorted { abs($0.medianDistance - toPin) < abs($1.medianDistance - toPin) }
            : patterns.sorted { $0.medianDistance > $1.medianDistance }
        var picked = Array(ranked.prefix(3))
        if let played = patterns.first(where: { $0.club == playedClub }), !picked.contains(played) {
            if picked.count == 3 { picked.removeLast() }
            picked.append(played)
        }
        return picked.sorted { $0.medianDistance > $1.medianDistance }
    }

    /// Where a shot finishes when aimed `aim` yards right of the pin line.
    /// The aim is measured at the club's usual distance.
    func finish(_ shot: PatternShot, aim: Double, median: Double) -> HolePoint {
        point(along: shot.distance, right: shot.side + (median > 0 ? aim * shot.distance / median : aim))
    }

    /// A point `along` yards toward the pin and `right` yards right of that line.
    public func point(along: Double, right: Double) -> HolePoint {
        let gap = max(toPin, 0.01)
        let ux = (pin.x - start.x) / gap, uy = (pin.y - start.y) / gap
        return HolePoint(x: start.x + ux * along + uy * right, y: start.y + uy * along - ux * right)
    }

    /// How far toward the pin a point is from the start.
    func along(_ p: HolePoint) -> Double {
        ((p.x - start.x) * (pin.x - start.x) + (p.y - start.y) * (pin.y - start.y)) / max(toPin, 0.01)
    }
}

/// What a ball finishes on, read from a hole's mapped shapes.
public struct PatternGround: Sendable {
    public enum Surface: Sendable, Equatable { case fairway, green, trouble, other }

    private struct Area: Sendable {
        let kind: CourseShapes.Kind
        let points: [HolePoint]
        let minX: Double, maxX: Double, minY: Double, maxY: Double

        init?(_ shape: HoleOverlayShape) {
            let xs = shape.points.map(\.x), ys = shape.points.map(\.y)
            guard shape.points.count >= 3, let minX = xs.min(), let maxX = xs.max(),
                  let minY = ys.min(), let maxY = ys.max() else { return nil }
            kind = shape.kind
            points = shape.points
            (self.minX, self.maxX, self.minY, self.maxY) = (minX, maxX, minY, maxY)
        }

        func contains(_ p: HolePoint) -> Bool {
            guard p.x >= minX, p.x <= maxX, p.y >= minY, p.y <= maxY else { return false }
            var inside = false
            var j = points.count - 1
            for i in points.indices {
                let a = points[i], b = points[j]
                if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
                j = i
            }
            return inside
        }
    }

    /// Topmost first: the reverse of the order the map draws them in.
    private let areas: [Area]
    public let hasFairway: Bool
    public let hasGreen: Bool

    public init(_ overlay: HoleOverlay) {
        let order: [CourseShapes.Kind] = [.bunker, .green, .tee, .fairway, .water]
        areas = order.flatMap { overlay.shapes(of: $0) }.compactMap(Area.init)
        hasFairway = areas.contains { $0.kind == .fairway }
        hasGreen = areas.contains { $0.kind == .green }
    }

    public func surface(at point: HolePoint) -> Surface {
        guard let area = areas.first(where: { $0.contains(point) }) else { return .other }
        switch area.kind {
        case .bunker, .water: return .trouble
        case .green: return .green
        case .fairway: return .fairway
        case .tee: return .other
        }
    }

    /// Whether the map has what a shot from `spot` is aimed at. Without it a
    /// percentage would be made up.
    public func canScore(_ spot: PatternSpot) -> Bool { spot.atGreen ? hasGreen : hasFairway }
}

/// An ellipse on the hole map, in yards.
public struct PatternRing: Sendable, Equatable {
    public let center: HolePoint
    public let major: Double
    public let minor: Double
    /// The long axis's angle from the hole's rightward axis, radians,
    /// turning toward the pin.
    public let angle: Double

    /// The share of shots the ring holds.
    public static let share = 0.8

    /// The ellipse shaped like the points' own spread, just big enough for
    /// `share` of them. Nil when they don't spread in both directions.
    static func around(_ points: [HolePoint]) -> PatternRing? {
        guard points.count >= 3 else { return nil }
        let n = Double(points.count)
        let mx = points.map(\.x).reduce(0, +) / n, my = points.map(\.y).reduce(0, +) / n
        var a = 0.0, b = 0.0, c = 0.0
        for p in points {
            a += (p.x - mx) * (p.x - mx) / n
            b += (p.x - mx) * (p.y - my) / n
            c += (p.y - my) * (p.y - my) / n
        }
        let determinant = a * c - b * b
        guard determinant > 1e-6 else { return nil }
        let reach = points.map { p -> Double in
            let x = p.x - mx, y = p.y - my
            return ((c * x * x - 2 * b * x * y + a * y * y) / determinant).squareRoot()
        }.sorted()
        let radius = reach[min(reach.count, Int((share * n).rounded(.up))) - 1]
        let half = (a + c) / 2
        let gap = ((a - c) * (a - c) / 4 + b * b).squareRoot()
        return PatternRing(center: HolePoint(x: mx, y: my), major: radius * (half + gap).squareRoot(),
                           minor: radius * max(0, half - gap).squareRoot(), angle: atan2(2 * b, a - c) / 2)
    }
}

/// One club's pattern laid on a hole with one aim.
public struct PatternOutcome: Sendable, Equatable {
    public struct Ball: Sendable, Equatable {
        public let point: HolePoint
        /// Nil when the hole isn't mapped well enough to say.
        public let surface: PatternGround.Surface?
    }

    public let balls: [Ball]
    public let ring: PatternRing?
    public let aimPoint: HolePoint
    /// Shots on the fairway (or green) off the tee, on the green otherwise.
    /// Nil, like `trouble`, when the hole isn't mapped well enough.
    public let hits: Int?
    /// Shots in mapped water or sand.
    public let trouble: Int?
    /// Median distance left to the pin, yards.
    public let toPin: Double
    /// Median distance past the pin, yards; negative is short.
    public let pastPin: Double
    /// Median distance right of the line to the pin, yards.
    public let medianSide: Double

    public var hitShare: Double? { hits.map { Double($0) / Double(max(balls.count, 1)) } }
    public var troubleShare: Double? { trouble.map { Double($0) / Double(max(balls.count, 1)) } }

    static func isHit(_ surface: PatternGround.Surface, _ spot: PatternSpot) -> Bool {
        surface == .green || (!spot.atGreen && surface == .fairway)
    }

    public static func of(_ pattern: ShotPattern, from spot: PatternSpot, aim: Int, on ground: PatternGround?) -> PatternOutcome {
        let ground = ground.flatMap { $0.canScore(spot) ? $0 : nil }
        let points = pattern.shots.map { spot.finish($0, aim: Double(aim), median: pattern.medianDistance) }
        let balls = points.map { Ball(point: $0, surface: ground?.surface(at: $0)) }
        let sides = pattern.shots.map { $0.side + Double(aim) * $0.distance / max(pattern.medianDistance, 1) }
        return PatternOutcome(
            balls: balls,
            ring: PatternRing.around(points),
            aimPoint: spot.point(along: pattern.medianDistance, right: Double(aim)),
            hits: ground.map { _ in balls.filter { $0.surface.map { isHit($0, spot) } ?? false }.count },
            trouble: ground.map { _ in balls.filter { $0.surface == .trouble }.count },
            toPin: ShotPattern.median(points.map { $0.distance(to: spot.pin) }),
            pastPin: ShotPattern.median(points.map { spot.along($0) }) - spot.toPin,
            medianSide: ShotPattern.median(sides)
        )
    }
}

/// The aim that suits a club's pattern on a hole.
public struct BestAim: Sendable, Equatable {
    /// Yards right of the pin line; negative is left.
    public let aim: Int
    public let hitShare: Double
    public let troubleShare: Double

    /// An aim must beat aiming straight by this much to be worth naming.
    /// With a few dozen shots, a smaller gain is one or two lucky balls.
    static let worthwhile = 0.05

    /// The aim with the most hits less shots in water or sand, or straight
    /// at the pin line when nothing clearly beats it. Nil when the hole
    /// isn't mapped well enough to count either.
    public static func find(_ pattern: ShotPattern, from spot: PatternSpot, on ground: PatternGround?) -> BestAim? {
        guard let ground, ground.canScore(spot), !pattern.shots.isEmpty else { return nil }
        let n = Double(pattern.shots.count)
        func result(_ aim: Int) -> BestAim {
            var hits = 0, trouble = 0
            for shot in pattern.shots {
                let surface = ground.surface(at: spot.finish(shot, aim: Double(aim), median: pattern.medianDistance))
                if PatternOutcome.isHit(surface, spot) { hits += 1 }
                if surface == .trouble { trouble += 1 }
            }
            return BestAim(aim: aim, hitShare: Double(hits) / n, troubleShare: Double(trouble) / n)
        }
        let straight = result(0)
        var best = straight
        // Nearest to straight first, so a tie keeps the smaller change.
        for offset in 1...spot.maxAim {
            for aim in [-offset, offset] {
                let next = result(aim)
                if next.score > best.score + 1e-9 { best = next }
            }
        }
        return best.score - straight.score >= worthwhile - 1e-9 ? best : straight
    }

    private var score: Double { hitShare - troubleShare }
}
