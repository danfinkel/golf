import Foundation
@testable import TrackManKit

/// A stroke as it was really played.
struct TrueStroke: Equatable {
    enum Trouble { case none, water, unlisted }

    let lie: Lie
    /// Distance to the pin before the stroke.
    let yards: Double
    /// A penalty stroke this shot ran into: `water` finishes in a penalty lie
    /// and is dropped in the rough, `unlisted` is only a gap in TrackMan's
    /// shot numbers. Either way the next stroke is played from the drop.
    var trouble = Trouble.none
    /// How far the ball went, yards; nil for straight at the pin.
    var went: Double?
    /// Where it was played from, yards, with the pin at 0, 0; nil for on the
    /// straight line from tee to pin.
    var spot: (x: Double, y: Double)?

    static func == (a: TrueStroke, b: TrueStroke) -> Bool {
        a.lie == b.lie && a.yards == b.yards && a.trouble == b.trouble && a.went == b.went
    }

    init(_ lie: Lie, _ yards: Double, trouble: Trouble = .none, went: Double? = nil, spot: (x: Double, y: Double)? = nil) {
        self.lie = lie
        self.yards = yards
        self.trouble = trouble
        self.went = went
        self.spot = spot
    }

    static func putt(_ feet: Double) -> TrueStroke { TrueStroke(.green, feet / 3) }
}

/// A hole where every stroke is known, first to last. The last one goes in.
struct TrueHole {
    let par: Int
    var strokes: [TrueStroke]

    var penalties: Int { strokes.filter { $0.trouble != .none }.count }
    var score: Int { strokes.count + penalties }
}

/// The ways TrackMan reports the same hole.
enum ReportFormat: String, CaseIterable {
    /// Only how far each ball went: what real GPS-tracked rounds look like.
    case groundDistance
    /// How far each ball went, and where it started and stopped.
    case positions
    /// Distance to the pin where each shot finished.
    case pinAtFinish
    /// Distance to the pin where each shot started.
    case pinAtStart

    func scorecard(_ hole: TrueHole, number: Int = 1) -> Scorecard.Hole {
        let meters = { (yards: Double) in yards / Units.yardsPerMeter }
        var shotNumber = 0
        // Somewhere on a course: the pin isn't at 0, 0 and there's a height.
        func place(_ stroke: TrueStroke?) -> Scorecard.Position? {
            guard self == .positions else { return nil }
            let spot: (x: Double, y: Double) = stroke.map { $0.spot ?? (x: 0, y: -$0.yards) } ?? (x: 0, y: 0)
            return .init(x: 740 + meters(spot.x), y: 12, z: -310 + meters(spot.y))
        }
        let shots = hole.strokes.enumerated().map { index, stroke -> Scorecard.HoleShot in
            let next = index + 1 < hole.strokes.count ? hole.strokes[index + 1] : nil
            let left = next?.yards ?? 0
            shotNumber += 1
            defer { if stroke.trouble == .unlisted { shotNumber += 1 } }
            let went = meters(stroke.went ?? abs(stroke.yards - left))
            let pin: Double?
            switch self {
            case .groundDistance, .positions: pin = nil
            case .pinAtFinish: pin = meters(left)
            case .pinAtStart: pin = meters(stroke.yards)
            }
            return Scorecard.HoleShot(
                shotNumber: shotNumber,
                club: stroke.lie == .green ? "Putter" : stroke.lie == .tee ? "Driver" : "7Iron",
                launchLie: Self.name(stroke.lie),
                finalLie: stroke.trouble == .water ? "Water" : next.map { Self.name($0.lie) } ?? "HoleCup",
                total: went, launchPosition: place(stroke), finalPosition: place(next),
                measurement: self == .groundDistance || self == .positions ? .init() : .init(total: went, distanceFromPin: pin))
        }
        return Scorecard.Hole(holeNumber: number, par: hole.par, distance: meters(hole.strokes[0].yards),
                              grossScore: hole.score, putts: hole.strokes.filter { $0.lie == .green }.count, shots: shots, pinPosition: place(nil))
    }

    func scorecards(_ holes: [TrueHole]) -> [Scorecard.Hole] {
        holes.enumerated().map { scorecard($1, number: $0 % 18 + 1) }
    }

    /// The names TrackMan uses.
    static func name(_ lie: Lie) -> String {
        switch lie {
        case .tee: return "Tee"
        case .fairway: return "Fairway"
        case .rough: return "Semirough"
        case .sand: return "Sand"
        case .recovery: return "Trees"
        case .fringe: return "Fringe"
        case .green: return "Green"
        case .penalty: return "Water"
        }
    }
}

enum SyntheticRounds {
    /// Eighteen tidy holes that put at least one shot in every bin.
    static let everyBin: [TrueHole] = {
        let templates = [
            TrueHole(par: 5, strokes: [TrueStroke(.tee, 540), TrueStroke(.fairway, 290), TrueStroke(.fairway, 75),
                                       .putt(15), .putt(2)]),
            TrueHole(par: 4, strokes: [TrueStroke(.tee, 450), TrueStroke(.rough, 220), TrueStroke(.sand, 25),
                                       .putt(7)]),
            TrueHole(par: 4, strokes: [TrueStroke(.tee, 400), TrueStroke(.fairway, 170), .putt(50), .putt(4)]),
            TrueHole(par: 4, strokes: [TrueStroke(.tee, 320), TrueStroke(.recovery, 120), TrueStroke(.rough, 40),
                                       .putt(12), .putt(1.5)]),
            TrueHole(par: 3, strokes: [TrueStroke(.tee, 165), TrueStroke(.fringe, 14), TrueStroke(.rough, 6),
                                       .putt(3)]),
            TrueHole(par: 3, strokes: [TrueStroke(.tee, 130), .putt(28), .putt(2.5)]),
        ]
        return templates + templates + templates
    }()

    /// `holes` with the first shot in `bin` of each of `count` holes duffed:
    /// hit again from the same spot. A duff costs exactly one stroke, in that
    /// bin, against any baseline, and changes nothing else.
    static func duffing(_ bin: StrokesOracle.Bin, times count: Int, in holes: [TrueHole]) -> [TrueHole] {
        var result = holes
        var planted = 0
        while planted < count {
            let before = planted
            for index in result.indices where planted < count {
                let hole = result[index]
                guard let at = hole.strokes.firstIndex(where: { StrokesOracle.bin($0, par: hole.par) == bin }) else { continue }
                result[index].strokes.insert(hole.strokes[at], at: at)
                planted += 1
            }
            precondition(planted > before, "no shot in \(bin)")
        }
        return result
    }

    /// Random golf, repeatable from its seed. Every ball moves straight at the
    /// pin and stops short of it, because a ground distance doesn't say which
    /// way a ball went; `wild` has the sideways misses.
    static func random(holes count: Int, seed: UInt64) -> [TrueHole] {
        var random = SeededRandom(seed: seed)
        func between(_ low: Double, _ high: Double) -> Double { low + (high - low) * Double(random.next(100_000)) / 100_000 }
        let offGreen: [Lie] = [.fairway, .fairway, .rough, .rough, .sand, .recovery, .fringe]
        return (0..<count).map { _ in
            let par = [3, 4, 4, 4, 5][random.next(5)]
            var yards = par == 3 ? between(90, 240) : par == 4 ? between(270, 480) : between(470, 620)
            var lie = Lie.tee
            var strokes: [TrueStroke] = []
            while true {
                if lie == .green {
                    strokes.append(TrueStroke(.green, yards))
                    // Tap-ins drop; the rest miss about half the time.
                    if yards < 0.6 || strokes.count > 12 || random.next(2) == 0 { break }
                    yards = max(yards * between(0.05, 0.4), 0.3)
                    continue
                }
                // A chip-in now and then.
                if lie != .tee, yards < 30, random.next(25) == 0 {
                    strokes.append(TrueStroke(lie, yards))
                    break
                }
                let trouble: TrueStroke.Trouble = [.water, .unlisted][random.next(2)]
                let troubled = yards > 60 && random.next(15) == 0
                strokes.append(TrueStroke(lie, yards, trouble: troubled ? trouble : .none))
                // One in twelve is a duff that dribbles a tenth of the way.
                let left = random.next(12) == 0 ? yards * 0.9 : yards * (yards > 260 ? between(0.3, 0.6) : between(0.03, 0.4))
                let onGreen = !troubled && left < 35 && random.next(3) > 0
                lie = troubled ? .rough : onGreen ? .green : offGreen[random.next(offGreen.count)]
                yards = max(left, 0.5)
            }
            return TrueHole(par: par, strokes: strokes)
        }
    }

    /// Golf in two dimensions: shots miss left, right, short and long, like a
    /// mid handicap's. On real tracked rounds the ground distances of a hole
    /// add up to about 10 yards more than its length; these do too.
    static func wild(holes count: Int, seed: UInt64) -> [TrueHole] {
        var random = SeededRandom(seed: seed)
        func unit() -> Double { (Double(random.next(1_000_000)) + 0.5) / 1_000_000 }
        func normal() -> Double { (-2 * log(unit())).squareRoot() * cos(2 * .pi * unit()) }
        return (0..<count).map { _ in
            let par = [3, 4, 4, 4, 5][random.next(5)]
            let length = par == 3 ? 120 + 80 * unit() : par == 4 ? 300 + 130 * unit() : 460 + 80 * unit()
            var x = 0.0, y = length // the pin is at 0, 0
            var lie = Lie.tee
            var strokes: [TrueStroke] = []
            while true {
                let left = (x * x + y * y).squareRoot()
                let putting = lie == .green
                // Aim at the pin, or as far as the club goes; try to get putts
                // a foot past.
                let aim = putting ? left + 0.3 : min(left, lie == .tee ? 215 : 180)
                let went = max(aim * (1 + (putting ? 0.12 : 0.09) * normal()), 0.1)
                let off = (putting ? 0.03 : 0.08) * normal()
                let (dx, dy) = (-x / left, -y / left)
                let (nx, ny) = (x + went * (dx * cos(off) - dy * sin(off)), y + went * (dy * cos(off) + dx * sin(off)))
                let after = (nx * nx + ny * ny).squareRoot()
                if strokes.count > 14 || (putting && (after < 0.35 || left < 0.8)) {
                    strokes.append(TrueStroke(lie, left, went: left, spot: (x, y)))
                    return TrueHole(par: par, strokes: strokes)
                }
                strokes.append(TrueStroke(lie, left, went: went, spot: (x, y)))
                (x, y) = after < 0.3 ? (0, 0.3) : (nx, ny)
                lie = putting || after < 12 ? .green : [.fairway, .fairway, .rough, .sand][random.next(4)]
            }
        }
    }
}
