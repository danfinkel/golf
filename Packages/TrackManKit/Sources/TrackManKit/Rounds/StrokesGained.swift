import Foundation

/// Where a shot is played from, read from TrackMan's lie names.
public enum Lie: String, Sendable, Equatable, CaseIterable {
    case tee, fairway, rough, sand, recovery, fringe, green, penalty

    /// TrackMan lie strings look like "Tee", "Fairway", "Green"; match loosely.
    public init?(trackMan raw: String?) {
        guard let raw = raw?.lowercased(), !raw.isEmpty else { return nil }
        if raw.contains("fringe") || raw.contains("apron") || raw.contains("collar") { self = .fringe }
        else if raw.contains("green") { self = .green }
        else if raw.contains("bunker") || raw.contains("sand") { self = .sand }
        else if raw.contains("water") || raw.contains("penalty") || raw.contains("hazard") || raw.contains("bounds") || raw == "ob" { self = .penalty }
        else if raw.contains("tree") || raw.contains("recovery") || raw.contains("wood") { self = .recovery }
        else if raw.contains("rough") { self = .rough }
        else if raw.contains("tee") { self = .tee }
        else if raw.contains("fairway") { self = .fairway }
        else { return nil }
    }
}

/// Approximate PGA Tour expected strokes to hole out, after Mark Broadie's
/// published tables. Off the green distances are yards; on the green, feet.
/// These are a fixed yardstick, so the useful read is which part of the
/// game loses the most, not the size of the number.
public enum StrokesBaseline {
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

    /// Expected strokes from a lie. `yards` is distance to the pin; on the
    /// green it is converted to feet.
    public static func expected(_ lie: Lie, yards: Double) -> Double {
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

public struct StrokesReport: Sendable, Equatable {
    public let rounds: Int
    public let holes: Int
    /// Holes that had tracked shots, followed or not. More than `holes` when
    /// some couldn't be followed from tee to cup.
    public let holesWithShots: Int
    public let categories: [CategoryGain]
    /// Strokes the categories don't explain, mostly penalties, per 18.
    public let otherPer18: Double
    public let totalPer18: Double
    public let proximity: [ProximityBand]
    public let putting: [PuttBand]
    public let threePutts: Int
    public let puttingHoles: Int
    /// Missed greens where the hole was still saved for par or better.
    public let scrambles: Int
    public let scrambleChances: Int
    public let parTypes: [ParTypeScore]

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

    /// The strokes of one hole, or nil when TrackMan did not record enough
    /// to follow the ball from tee to cup.
    static func steps(for hole: Scorecard.Hole) -> (steps: [Step], firstPuttFeet: Double?, putts: Int?)? {
        guard let par = hole.par, let lengthMeters = hole.distance, lengthMeters > 0,
              let score = hole.grossScore, score > 0,
              let shots = hole.shots?.sorted(by: { ($0.shotNumber ?? 0) < ($1.shotNumber ?? 0) }), !shots.isEmpty
        else { return nil }

        var steps: [Step] = []
        var startYards = Units.yards(fromMeters: lengthMeters)
        var startLie = Lie.tee
        var firstPuttFeet: Double?
        var holed = false
        // Penalty strokes: score that no tracked swing accounts for.
        var penalties = 0

        // TrackMan's distanceFromPin should be where the ball finished. If the
        // first shot reports the full hole length instead, the field is the
        // starting distance, so read each shot's finish from the next shot.
        let reported = shots.map { $0.measurement?.distanceFromPin }
        // 10% slack: the scorecard length and the measured tee position differ
        // a little, and a missed match here misreads every shot on the hole.
        let startsAtTee = shots.count > 1 && reported[0].map { abs($0 - lengthMeters) / lengthMeters < 0.1 } == true
        let finishes: [Double?] = startsAtTee ? Array(reported.dropFirst()) + [nil] : reported

        for (index, shot) in shots.enumerated() {
            if index > 0, let lie = Lie(trackMan: shot.launchLie) { startLie = lie }
            let isLast = index == shots.count - 1
            let endMeters = finishes[index]
            // Some shots carry no final lie; the next shot's launch lie is
            // the same place.
            let nextLie = index + 1 < shots.count ? Lie(trackMan: shots[index + 1].launchLie) : nil
            let endLie = Lie(trackMan: shot.finalLie) ?? nextLie
            let finishedInCup = (endMeters.map { $0 < 0.05 } ?? false)
                || (shot.finalLie?.lowercased().contains("hole") ?? false)
                || (shot.finalLie?.lowercased().contains("cup") ?? false)

            let category: StrokeCategory
            if startLie == .green { category = .putting }
            else if startLie == .tee && par >= 4 { category = .driving }
            else if startYards <= StrokeCategory.shortGameYards { category = .shortGame }
            else { category = .approach }
            if category == .putting && firstPuttFeet == nil { firstPuttFeet = startYards * feetPerYard }

            let start = startLie == .tee && par == 3
                ? StrokesBaseline.expected(.fairway, yards: startYards)
                : StrokesBaseline.expected(startLie, yards: startYards)
            if finishedInCup || (isLast && endMeters == nil && steps.count + 1 + penalties == score) {
                steps.append(Step(category: category, gained: start - 1, startYards: startYards, endYards: 0, endLie: nil))
                holed = true
                break
            }
            guard let endMeters, let endLie else { return nil }
            let endYards = Units.yards(fromMeters: endMeters)
            let end = StrokesBaseline.expected(endLie, yards: endYards)
            steps.append(Step(category: category, gained: start - end - 1, startYards: startYards, endYards: endYards, endLie: endLie))
            if endLie == .penalty { penalties += 1 }
            startYards = endYards
            startLie = endLie == .penalty ? .rough : endLie
        }

        var putts = steps.filter { $0.category == .putting }.count
        if holed {
            // Shots missing from the list would otherwise show up as huge
            // "penalties", so only count holes whose strokes add up.
            guard steps.count + penalties == score else { return nil }
        } else {
            // The ball is on the green and the rest is score only: putts
            // entered as a count, or a conceded putt (a gimme) after tracked
            // ones. Either way the score says how many strokes are left.
            let remaining = score - steps.count - penalties
            guard startLie == .green, (1...6).contains(remaining) else { return nil }
            if firstPuttFeet == nil { firstPuttFeet = startYards * feetPerYard }
            putts += remaining
            let expected = StrokesBaseline.expected(.green, yards: startYards)
            steps.append(Step(category: .putting, gained: expected - Double(remaining), startYards: startYards, endYards: 0, endLie: nil))
        }
        return (steps, firstPuttFeet, putts > 0 ? putts : hole.putts)
    }

    /// Strokes gained against the tour baseline plus supporting stats, for a
    /// set of rounds (each a list of holes).
    public static func analyze(_ rounds: [[Scorecard.Hole]]) -> StrokesReport {
        var byCategory: [StrokeCategory: (strokes: Double, shots: Int)] = [:]
        var holesCounted = 0
        var holesWithShots = 0
        var roundsCounted = 0
        var totalGained = 0.0
        var approachEnds: [String: [(feet: Double, green: Bool)]] = [:]
        var putts: [String: [Int]] = [:]
        var threePutts = 0, puttingHoles = 0, scrambles = 0, scrambleChances = 0
        var parType: [Int: [Int]] = [:]

        for holes in rounds {
            var countedHere = false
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
                guard let result = steps(for: hole), let par = hole.par, let score = hole.grossScore,
                      let length = hole.distance else { continue }
                countedHere = true
                holesCounted += 1
                let teeYards = Units.yards(fromMeters: length)
                // Par 3 tee shots are approaches, so start them from the fairway table.
                let holeStart = par >= 4 ? StrokesBaseline.expected(.tee, yards: teeYards) : StrokesBaseline.expected(.fairway, yards: teeYards)
                totalGained += holeStart - Double(score)
                for step in result.steps {
                    byCategory[step.category, default: (0, 0)].strokes += step.gained
                    byCategory[step.category, default: (0, 0)].shots += 1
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
        let explained = categories.map(\.strokes).reduce(0, +)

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

        return StrokesReport(
            rounds: roundsCounted, holes: holesCounted, holesWithShots: holesWithShots, categories: categories,
            otherPer18: (totalGained - explained) * scale, totalPer18: totalGained * scale,
            proximity: proximity, putting: putting,
            threePutts: threePutts, puttingHoles: puttingHoles,
            scrambles: scrambles, scrambleChances: scrambleChances, parTypes: parTypes
        )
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
