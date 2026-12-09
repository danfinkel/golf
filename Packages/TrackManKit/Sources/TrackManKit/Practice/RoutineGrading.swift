import Foundation

/// Assigns a session's shots to a routine's drills.
public enum DrillMatcher {
    /// For each shot (in the order hit), the index of the drill it belongs
    /// to, or nil for a shot outside every drill (warm-up, another club).
    ///
    /// Drills are worked through in order. Back-to-back drills with the same
    /// club form one block (a wedge ladder, say). A block's shots are that
    /// club's shots from where the last block ended up to the first shot
    /// with the next block's club. When there are more of them than the
    /// block needs, the extra ones at the start are taken as warm-up. The
    /// block's shots then fill its drills in order.
    public static func match(drills: [Drill], clubs: [String]) -> [Int?] {
        var assignment = [Int?](repeating: nil, count: clubs.count)
        var blocks: [(club: String, drills: [Int])] = []
        for (index, drill) in drills.enumerated() {
            if let last = blocks.last, last.club == drill.club {
                blocks[blocks.count - 1].drills.append(index)
            } else {
                blocks.append((drill.club, [index]))
            }
        }

        var cursor = 0
        for (b, block) in blocks.enumerated() {
            guard let first = clubs[cursor...].firstIndex(of: block.club) else { continue }
            // The block ends where a later block's club first appears (the
            // next one, or a later one if the next club was never hit).
            let laterClubs = Set(blocks[(b + 1)...].map(\.club)).subtracting([block.club])
            let end = clubs[first...].firstIndex { laterClubs.contains($0) } ?? clubs.count
            let candidates = (first..<end).filter { clubs[$0] == block.club }
            let needed = block.drills.reduce(0) { $0 + max(drills[$1].shotCount, 0) }
            let taken = Array(candidates.suffix(needed))
            var position = 0
            for drillIndex in block.drills {
                for _ in 0..<max(drills[drillIndex].shotCount, 0) where position < taken.count {
                    assignment[taken[position]] = drillIndex
                    position += 1
                }
            }
            if let last = taken.last { cursor = last + 1 } else { cursor = end }
            if cursor >= clubs.count { break }
        }
        return assignment
    }
}

/// How one target went across a drill's shots.
public struct TargetResult: Sendable, Equatable {
    public let target: DrillTarget
    public let measured: Int
    public let hits: Int
    public let under: Int
    public let over: Int
    /// Average of the metric, display units.
    public let average: Double?

    public var hitRate: Double? { measured > 0 ? Double(hits) / Double(measured) : nil }

    /// "3 short, 1 long", or nil with no misses.
    public var missSummary: String? {
        let words = target.missWords
        var parts: [String] = []
        if under > 0 { parts.append("\(under) \(words.under)") }
        if over > 0 { parts.append("\(over) \(words.over)") }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}

/// One drill's grade.
public struct DrillResult: Sendable, Equatable, Identifiable {
    public let index: Int
    public let drill: Drill
    /// Per assigned shot, in order: true hit, false miss, nil not measured.
    public let shotOutcomes: [Bool?]
    public let targets: [TargetResult]

    public var id: Int { index }
    public var assigned: Int { shotOutcomes.count }
    public var graded: Int { shotOutcomes.compactMap { $0 }.count }
    public var hits: Int { shotOutcomes.filter { $0 == true }.count }
    /// Shots the drill called for that the session didn't have.
    public var missingShots: Int { max(drill.shotCount - assigned, 0) }
    public var hitRate: Double? { graded > 0 ? Double(hits) / Double(graded) : nil }
}

/// The grade for one run of a routine against one session.
public struct RoutineEvaluation: Sendable, Equatable {
    public let drills: [DrillResult]
    /// Shots in the session that no drill used.
    public let unassignedShots: Int

    /// The average of the drills' hit rates, each drill counting the same,
    /// so a 5-ball drill weighs as much as a 10-ball one. Nil when no shot
    /// could be graded.
    public var score: Double? {
        let rates = drills.compactMap(\.hitRate)
        return rates.isEmpty ? nil : rates.reduce(0, +) / Double(rates.count)
    }

    public var totalHits: Int { drills.reduce(0) { $0 + $1.hits } }
    public var totalGraded: Int { drills.reduce(0) { $0 + $1.graded } }

    /// The drill with the lowest hit rate, to work on next.
    public var weakest: DrillResult? {
        drills.filter { $0.hitRate != nil }.min { ($0.hitRate ?? 0) < ($1.hitRate ?? 0) }
    }

    /// Plain-language facts for the coach's note. Every number is computed here.
    public var facts: [String] {
        var lines: [String] = []
        if let score { lines.append("Overall score \(Int((score * 100).rounded()))% (\(totalHits) of \(totalGraded) graded shots hit the targets).") }
        for result in drills {
            var line = "Drill \(result.index + 1), \(result.drill.name) with \(ClubMetrics.label(result.drill.club)): "
            if let rate = result.hitRate {
                line += "\(result.hits) of \(result.graded) hit (\(Int((rate * 100).rounded()))%)."
            } else {
                line += "no graded shots."
            }
            if result.missingShots > 0 { line += " \(result.missingShots) of \(result.drill.shotCount) planned shots weren't hit." }
            for target in result.targets {
                line += " Target \(target.target.label)"
                if let average = target.average { line += ", average \(target.target.metric.format(average))" }
                if let misses = target.missSummary { line += ", misses: \(misses)" }
                line += "."
            }
            lines.append(line)
        }
        if unassignedShots > 0 { lines.append("\(unassignedShots) shots in the session were warm-up or outside the drills.") }
        return lines
    }
}

public enum RoutineGrader {
    /// Grades `shots` (in the order hit) given which drill each belongs to.
    public static func evaluate(drills: [Drill], shots: [ShotRecord], assignment: [Int?]) -> RoutineEvaluation {
        var byDrill = [[ShotRecord]](repeating: [], count: drills.count)
        var unassigned = 0
        for (shot, drillIndex) in zip(shots, assignment + [Int?](repeating: nil, count: max(shots.count - assignment.count, 0))) {
            if let drillIndex, drills.indices.contains(drillIndex) {
                byDrill[drillIndex].append(shot)
            } else {
                unassigned += 1
            }
        }
        let results = drills.enumerated().map { index, drill in
            grade(drill: drill, index: index, shots: byDrill[index])
        }
        return RoutineEvaluation(drills: results, unassignedShots: unassigned)
    }

    static func grade(drill: Drill, index: Int, shots: [ShotRecord]) -> DrillResult {
        let outcomes: [Bool?] = shots.map { shot in
            let measured = drill.targets.compactMap { $0.outcome(shot) }
            // A shot is graded on the targets it was measured for; with none
            // measured it can't be graded at all.
            guard !measured.isEmpty, !drill.targets.isEmpty else { return nil }
            return measured.allSatisfy { $0 == .hit }
        }
        let targets = drill.targets.map { target -> TargetResult in
            let values = shots.compactMap { $0.value(target.metric) }.filter(\.isFinite)
            let results = values.map(target.outcome(displayValue:))
            return TargetResult(
                target: target, measured: values.count,
                hits: results.filter { $0 == .hit }.count,
                under: results.filter { $0 == .under }.count,
                over: results.filter { $0 == .over }.count,
                average: values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
            )
        }
        return DrillResult(index: index, drill: drill, shotOutcomes: outcomes, targets: targets)
    }
}

/// One past run of a routine, for trends.
public struct RoutineRunPoint: Sendable, Equatable, Identifiable {
    public let id: String
    public let date: Date
    public let score: Double
    /// Hit rate per drill name, for drills that were graded.
    public let drillRates: [String: Double]

    public init(id: String, date: Date, score: Double, drillRates: [String: Double]) {
        self.id = id
        self.date = date
        self.score = score
        self.drillRates = drillRates
    }
}

/// How a routine's score has moved across runs.
public struct RoutineTrend: Sendable, Equatable {
    /// Oldest first.
    public let points: [RoutineRunPoint]

    public init(points: [RoutineRunPoint]) {
        self.points = points.sorted { $0.date < $1.date }
    }

    public var latest: RoutineRunPoint? { points.last }
    public var best: RoutineRunPoint? { points.max { $0.score < $1.score } }

    /// Average score of the last `window` runs.
    public func recentAverage(window: Int = 5) -> Double? {
        let recent = points.suffix(window)
        return recent.isEmpty ? nil : recent.map(\.score).reduce(0, +) / Double(recent.count)
    }

    /// Latest score minus the one before it.
    public var change: Double? {
        guard points.count >= 2 else { return nil }
        return points[points.count - 1].score - points[points.count - 2].score
    }

    /// Per drill name, the change in hit rate from the first run that had
    /// the drill to the latest, for drills graded at least twice.
    public var drillChanges: [DrillChange] {
        var names: [String] = []
        for point in points { for name in point.drillRates.keys.sorted() where !names.contains(name) { names.append(name) } }
        return names.compactMap { name in
            let rates = points.compactMap { $0.drillRates[name] }
            guard rates.count >= 2, let first = rates.first, let latest = rates.last else { return nil }
            return DrillChange(name: name, first: first, latest: latest)
        }
    }
}

/// One drill's hit rate on its first graded run and its latest.
public struct DrillChange: Sendable, Equatable, Identifiable {
    public let name: String
    public let first: Double
    public let latest: Double
    public var id: String { name }
}
