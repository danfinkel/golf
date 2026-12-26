import Foundation
@testable import TrackManKit

/// A second, independent answer to "where are strokes gained and lost?".
///
/// It works from holes whose every stroke is known (`TrueHole`), and keeps its
/// own copy of the baseline tables, the handicap adjustment and the distance
/// bins. The duplication is the point: changing a number in the app without
/// changing it here fails the harness. If a change is meant, make it in both.
enum StrokesOracle {
    // MARK: Bins

    /// One row of the "By distance" card. Off the green `low` and `high` are
    /// yards; for putts, feet. A bin holds `low` up to but not including `high`.
    struct Bin: Hashable, CustomStringConvertible {
        let category: StrokeCategory
        let label: String
        let low: Double
        let high: Double

        var description: String { "\(category.title) \(label)" }
        /// Yards per unit of `low` and `high`.
        var unit: Double { category == .putting ? 1.0 / 3 : 1 }
        /// A typical starting distance in this bin, yards.
        var middle: Double { (low + min(high, low * 1.2 + 10)) / 2 * unit }
    }

    /// In the order the card lists them. The lowest driving bin starts at 250
    /// and approach at just over 50, the shortest shots of their kind.
    static let bins: [Bin] = [
        Bin(category: .driving, label: "500+ yd", low: 500, high: .infinity),
        Bin(category: .driving, label: "425–500 yd", low: 425, high: 500),
        Bin(category: .driving, label: "350–425 yd", low: 350, high: 425),
        Bin(category: .driving, label: "Under 350 yd", low: 250, high: 350),
        Bin(category: .approach, label: "200+ yd", low: 200, high: .infinity),
        Bin(category: .approach, label: "150–200 yd", low: 150, high: 200),
        Bin(category: .approach, label: "100–150 yd", low: 100, high: 150),
        Bin(category: .approach, label: "50–100 yd", low: 50, high: 100),
        Bin(category: .shortGame, label: "30–50 yd", low: 30, high: 50),
        Bin(category: .shortGame, label: "20–30 yd", low: 20, high: 30),
        Bin(category: .shortGame, label: "10–20 yd", low: 10, high: 20),
        Bin(category: .shortGame, label: "Under 10 yd", low: 1, high: 10),
        Bin(category: .putting, label: "40+ ft", low: 40, high: .infinity),
        Bin(category: .putting, label: "20–40 ft", low: 20, high: 40),
        Bin(category: .putting, label: "10–20 ft", low: 10, high: 20),
        Bin(category: .putting, label: "5–10 ft", low: 5, high: 10),
        Bin(category: .putting, label: "Under 5 ft", low: 1, high: 5),
    ]

    static func bin(_ stroke: TrueStroke, par: Int) -> Bin {
        let category: StrokeCategory
        if stroke.lie == .green { category = .putting }
        else if stroke.lie == .tee, par > 3 { category = .driving }
        else { category = stroke.yards > 50 ? .approach : .shortGame }
        // Furthest first, so the first bin that starts below the shot is its
        // bin; anything shorter than every `low` belongs in the last.
        let ladder = bins.filter { $0.category == category }
        return ladder.first { stroke.yards >= $0.low * $0.unit } ?? ladder[ladder.count - 1]
    }

    // MARK: Expected strokes

    /// Mark Broadie's PGA Tour averages: yards (feet for putts), strokes.
    static let tables: [Lie: [(x: Double, strokes: Double)]] = [
        .tee: [(100, 2.92), (120, 2.99), (140, 2.97), (160, 2.99), (180, 3.05), (200, 3.12), (220, 3.17), (240, 3.25),
               (260, 3.45), (280, 3.65), (300, 3.71), (320, 3.79), (340, 3.86), (360, 3.92), (380, 3.96), (400, 3.99),
               (420, 4.02), (440, 4.08), (460, 4.17), (480, 4.28), (500, 4.41), (520, 4.54), (540, 4.65), (560, 4.74),
               (580, 4.79), (600, 4.82)],
        .fairway: [(0, 1.9), (5, 2.10), (10, 2.18), (20, 2.40), (40, 2.60), (60, 2.70), (80, 2.75), (100, 2.80),
                   (120, 2.85), (140, 2.91), (160, 2.98), (180, 3.08), (200, 3.19), (220, 3.32), (240, 3.45),
                   (260, 3.58), (280, 3.69), (300, 3.78), (350, 3.95), (400, 4.11), (500, 4.53), (600, 4.82)],
        .rough: [(0, 2.1), (5, 2.30), (10, 2.40), (20, 2.59), (40, 2.78), (60, 2.91), (80, 2.96), (100, 3.02),
                 (120, 3.08), (140, 3.15), (160, 3.23), (180, 3.31), (200, 3.42), (220, 3.53), (240, 3.64),
                 (260, 3.74), (280, 3.83), (300, 3.90), (400, 4.30), (600, 5.0)],
        .sand: [(0, 2.2), (5, 2.40), (10, 2.43), (20, 2.53), (40, 2.82), (60, 3.15), (80, 3.24), (100, 3.23),
                (120, 3.21), (140, 3.22), (160, 3.28), (180, 3.40), (200, 3.55), (220, 3.70), (240, 3.84),
                (260, 3.93), (300, 4.04), (400, 4.4)],
        .recovery: [(0, 2.7), (50, 3.0), (100, 3.80), (200, 3.87), (300, 4.20), (400, 4.6)],
        .green: [(1, 1.0), (2, 1.01), (3, 1.04), (4, 1.13), (5, 1.23), (6, 1.34), (7, 1.42), (8, 1.50), (9, 1.56),
                 (10, 1.61), (15, 1.78), (20, 1.87), (30, 1.98), (40, 2.06), (50, 2.14), (60, 2.21), (90, 2.40),
                 (120, 2.6)],
    ]

    /// Strokes a typical golfer of `handicap` needs to hole out.
    static func expected(_ stroke: TrueStroke, par: Int, handicap: Double) -> Double {
        // A par 3 tee shot is an approach off a perfect lie, and the fringe
        // plays like fairway.
        let lie: Lie = (stroke.lie == .tee && par == 3) || stroke.lie == .fringe ? .fairway : stroke.lie
        let yards = stroke.yards
        let table = tables[lie]!
        let x = lie == .green ? yards * 3 : yards
        var tour = x <= table[0].x ? table[0].strokes : table[table.count - 1].strokes
        for i in 1..<table.count where x > table[i - 1].x && x <= table[i].x {
            let share = (x - table[i - 1].x) / (table[i].x - table[i - 1].x)
            tour = table[i - 1].strokes * (1 - share) + table[i].strokes * share
        }
        // What an 18 handicap adds to a tour pro, who counts as a plus 3.
        let capped = min(yards, 300)
        let extra: Double
        switch lie {
        case .tee: extra = 0.4 + 0.002 * min(yards, 650)
        case .rough: extra = 0.38 + 0.0027 * capped
        case .sand: extra = 0.62 + 0.002 * capped
        case .recovery: extra = 0.52 + 0.003 * capped
        case .green: extra = 0.22 * min(max((yards * 3 - 1) / 5, 0), 1) + 0.002 * max(yards * 3 - 30, 0)
        default: extra = 0.33 + 0.0025 * capped
        }
        return tour + (handicap + 3) / 21 * extra
    }

    // MARK: The answer

    struct Tally: Equatable {
        var strokes = 0.0
        var shots = 0
    }

    struct Answer {
        var bins: [Bin: Tally] = [:]
        var holes = 0
        var penalties = 0
        /// Expected score less score, everything included.
        var total = 0.0

        func category(_ category: StrokeCategory) -> Tally {
            bins.filter { $0.key.category == category }.values.reduce(into: Tally()) {
                $0.strokes += $1.strokes
                $0.shots += $1.shots
            }
        }
    }

    static func answer(_ holes: [TrueHole], handicap: Double) -> Answer {
        var result = Answer()
        for hole in holes {
            result.holes += 1
            result.penalties += hole.penalties
            result.total += expected(hole.strokes[0], par: hole.par, handicap: handicap) - Double(hole.score)
            for (index, stroke) in hole.strokes.enumerated() {
                let after = index + 1 < hole.strokes.count
                    ? expected(hole.strokes[index + 1], par: hole.par, handicap: handicap) : 0
                result.bins[bin(stroke, par: hole.par), default: Tally()].strokes
                    += expected(stroke, par: hole.par, handicap: handicap) - after - 1
                result.bins[bin(stroke, par: hole.par), default: Tally()].shots += 1
            }
        }
        return result
    }
}
