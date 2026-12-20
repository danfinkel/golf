import Foundation

/// A course's mapped shapes from OpenStreetMap: each hole's tee-to-green
/// line and the greens, fairways, tees, bunkers and water around them. The
/// course-shapes server function fetches them once per course and shares
/// them; the app draws them under a hole's shot traces.
///
/// Coordinates are meters east and north of a point near the course, as
/// `[east, north]` pairs, so no map projection is needed on the phone.
public struct CourseShapes: Codable, Sendable, Equatable {
    public struct Hole: Codable, Sendable, Equatable {
        /// The hole number as mapped ("1", "10"); OSM's `ref`.
        public let ref: String
        public let par: Int?
        /// Tee to green, `[east, north]` meters.
        public let line: [[Double]]

        public init(ref: String, par: Int?, line: [[Double]]) {
            self.ref = ref
            self.par = par
            self.line = line
        }

        /// The number in `ref`, ignoring anything around it ("Hole 7" is 7).
        public var number: Int? {
            let digits = ref.drop { !$0.isNumber }.prefix { $0.isNumber }
            return Int(digits)
        }
    }

    public enum Kind: String, Codable, Sendable, CaseIterable {
        case water, fairway, tee, green, bunker
    }

    public struct Feature: Codable, Sendable, Equatable {
        /// One of `Kind`'s raw values. A kind this version doesn't know is
        /// kept but not drawn, so a newer server can't break an older app.
        public let kind: String
        /// A closed outline, `[east, north]` meters.
        public let ring: [[Double]]

        public init(kind: Kind, ring: [[Double]]) {
            self.kind = kind.rawValue
            self.ring = ring
        }

        public var knownKind: Kind? { Kind(rawValue: kind) }
    }

    public let holes: [Hole]
    public let features: [Feature]
    /// The OpenStreetMap course the shapes came from, for attribution.
    public let source: String?

    public init(holes: [Hole], features: [Feature], source: String?) {
        self.holes = holes
        self.features = features
        self.source = source
    }
}

/// One shape drawn on a hole map, in the map's straightened hole yards.
public struct HoleOverlayShape: Sendable, Equatable {
    public let kind: CourseShapes.Kind
    public let points: [HolePoint]
}

/// A hole's real shapes, laid along the straight tee-to-pin line the shot
/// traces use. Drawn in the order given: water, fairways, tees, greens,
/// then bunkers on top.
public struct HoleOverlay: Sendable, Equatable {
    public let shapes: [HoleOverlayShape]

    public func shapes(of kind: CourseShapes.Kind) -> [HoleOverlayShape] { shapes.filter { $0.kind == kind } }
}

public enum HoleOverlayBuilder {
    /// Whether a mapped hole's length fits the one played. Holes are often
    /// mapped from the back tees, so a mapped hole may be up to 45% longer;
    /// one more than 15% shorter is a different hole. Within 45 yards always
    /// fits. The course-shapes server uses the same test.
    static func lengthsAgree(mapped: Double, played: Double) -> Bool {
        let gap = mapped - played
        if abs(gap) <= 45 { return true }
        return gap > 0 ? mapped <= played * 1.45 : mapped >= played * 0.85
    }
    /// Shapes this close to the hole line, meters, are drawn with it.
    static let corridorMeters = 60.0
    /// Edges are split to this length, meters, so they follow a dogleg.
    static let maxEdgeMeters = 6.0

    /// The hole's mapped shapes, straightened along its tee-to-green line so
    /// the green sits at the pin, or nil when the course has no matching
    /// hole. A hole matches by number, par and length (`lengthsAgree`), so
    /// the wrong course or a mismatched hole draws nothing rather than
    /// something misleading.
    public static func overlay(holeNumber: Int?, par: Int?, lengthYards: Double, shapes: CourseShapes) -> HoleOverlay? {
        guard let holeNumber, lengthYards > 0 else { return nil }
        let candidates: [(line: [Vec], yards: Double)] = shapes.holes.compactMap { hole in
            guard hole.number == holeNumber else { return nil }
            if let par, let mapped = hole.par, mapped != par { return nil }
            var line = hole.line.compactMap(Vec.init)
            guard line.count >= 2 else { return nil }
            line = oriented(line, greens: shapes.features.filter { $0.knownKind == .green })
            let yards = Polyline(line).length * Units.yardsPerMeter
            guard lengthsAgree(mapped: yards, played: lengthYards) else { return nil }
            return (line, yards)
        }
        guard let best = candidates.min(by: { abs($0.yards - lengthYards) < abs($1.yards - lengthYards) }) else { return nil }

        let path = Polyline(best.line)
        // Line the green end up with the pin; tees may differ in length.
        let shift = lengthYards - best.yards
        var drawn: [HoleOverlayShape] = []
        for kind in CourseShapes.Kind.allCases {
            for feature in shapes.features where feature.knownKind == kind {
                let ring = feature.ring.compactMap(Vec.init)
                guard ring.count >= 3, path.isNear(ring, within: corridorMeters) else { continue }
                let points = densified(ring).map { point -> HolePoint in
                    let (along, lateral) = path.project(point)
                    return HolePoint(x: lateral * Units.yardsPerMeter, y: along * Units.yardsPerMeter + shift)
                }
                drawn.append(HoleOverlayShape(kind: kind, points: points))
            }
        }
        return drawn.isEmpty ? nil : HoleOverlay(shapes: drawn)
    }

    /// The line from tee to green: reversed when a green sits at its start
    /// and not at its end, for holes mapped the wrong way round.
    static func oriented(_ line: [Vec], greens: [CourseShapes.Feature]) -> [Vec] {
        guard let first = line.first, let last = line.last else { return line }
        let centers = greens.compactMap { Vec.centroid($0.ring.compactMap(Vec.init)) }
        let near = { (p: Vec) in centers.contains { $0.distance(to: p) < 30 } }
        return near(first) && !near(last) ? Array(line.reversed()) : line
    }

    static func densified(_ ring: [Vec]) -> [Vec] {
        var out: [Vec] = []
        for (index, a) in ring.enumerated() {
            out.append(a)
            let b = ring[(index + 1) % ring.count]
            let pieces = Int((a.distance(to: b) / maxEdgeMeters).rounded(.up))
            if pieces > 1 {
                for step in 1..<pieces {
                    out.append(a + (b - a) * (Double(step) / Double(pieces)))
                }
            }
        }
        return out
    }
}

// MARK: - Geometry

/// A point or vector in meters, east and north.
struct Vec: Equatable {
    var x: Double
    var y: Double

    init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    init?(_ pair: [Double]) {
        guard pair.count >= 2, pair[0].isFinite, pair[1].isFinite else { return nil }
        self.init(x: pair[0], y: pair[1])
    }

    static func + (a: Vec, b: Vec) -> Vec { Vec(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: Vec, b: Vec) -> Vec { Vec(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: Vec, s: Double) -> Vec { Vec(x: a.x * s, y: a.y * s) }
    func dot(_ o: Vec) -> Double { x * o.x + y * o.y }
    var length: Double { (x * x + y * y).squareRoot() }
    func distance(to o: Vec) -> Double { (self - o).length }

    static func centroid(_ points: [Vec]) -> Vec? {
        guard !points.isEmpty else { return nil }
        let sum = points.reduce(Vec(x: 0, y: 0), +)
        return sum * (1 / Double(points.count))
    }
}

/// A hole's tee-to-green line, for measuring points along and across it.
struct Polyline {
    let points: [Vec]
    /// Distance along the line to each point.
    let starts: [Double]
    let length: Double

    init(_ points: [Vec]) {
        self.points = points
        var starts: [Double] = [0]
        for i in 1..<max(1, points.count) {
            starts.append(starts[i - 1] + points[i - 1].distance(to: points[i]))
        }
        self.starts = starts
        length = starts.last ?? 0
    }

    /// How far along the line a point is and how far right of it, meters.
    /// Before the tee and past the green the end segments carry on straight.
    func project(_ p: Vec) -> (along: Double, lateral: Double) {
        var best = (along: 0.0, lateral: 0.0, gap: Double.infinity)
        let last = points.count - 2
        for i in 0...max(0, last) {
            let a = points[i]
            let b = points[min(i + 1, points.count - 1)]
            let d = b - a
            let len = d.length
            guard len > 0.01 else { continue }
            let unit = d * (1 / len)
            var t = (p - a).dot(unit)
            if i > 0 { t = max(t, 0) }
            if i < last { t = min(t, len) }
            let foot = a + unit * t
            let gap = p.distance(to: foot)
            if gap < best.gap {
                // Right of travel: north-bound, east is right.
                let right = Vec(x: unit.y, y: -unit.x)
                best = (starts[i] + t, (p - foot).dot(right), gap)
            }
        }
        return (best.along, best.lateral)
    }

    /// Whether any point of the outline, or its middle, lies beside the line
    /// between a little before the tee and a little past the green.
    func isNear(_ ring: [Vec], within meters: Double) -> Bool {
        let check = ring + [Vec.centroid(ring)].compactMap { $0 }
        return check.contains { p in
            let (along, lateral) = project(p)
            return abs(lateral) <= meters && along >= -40 && along <= length + 50
        }
    }
}
