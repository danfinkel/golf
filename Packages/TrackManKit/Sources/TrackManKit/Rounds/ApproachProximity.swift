import Foundation

/// How close approach shots finish, in 25 yard steps from 50 to 200 yards.
public struct ApproachBucket: Sendable, Equatable, Identifiable {
    /// Where the band starts and ends, yards to the pin (start included).
    public let fromYards: Int
    public let toYards: Int
    public let shots: Int
    /// Average distance to the pin after the shot, feet; nil with no shots.
    public let averageFeet: Double?
    /// Shots that finished on the green, or in the hole.
    public let greens: Int

    public var id: Int { fromYards }
    public var label: String { "\(fromYards)–\(toYards)" }
    public var greenShare: Double? { shots > 0 ? Double(greens) / Double(shots) : nil }
}

public struct ApproachProximityReport: Sendable, Equatable {
    /// Every band from 50 to 200 yards, nearest first, including empty ones.
    public let buckets: [ApproachBucket]

    /// Approach shots from 50 to 200 yards.
    public var shots: Int { buckets.reduce(0) { $0 + $1.shots } }

    /// Average feet left over every shot from 50 to 200 yards.
    public var averageFeet: Double? {
        let total = buckets.reduce(0.0) { $0 + ($1.averageFeet ?? 0) * Double($1.shots) }
        return shots > 0 ? total / Double(shots) : nil
    }

    public func bucket(from yards: Int) -> ApproachBucket? { buckets.first { $0.fromYards == yards } }
}

/// Feet left to the pin after approach shots, by starting distance. Uses the
/// same tee-to-cup reading as strokes gained, so only holes that can be
/// followed shot by shot count. Every lie counts (fairway, rough, sand) and
/// par 3 tee shots do too; tee shots on par 4s and 5s are drives and don't.
public enum ApproachProximity {
    public static let minYards = 50
    public static let maxYards = 200
    public static let stepYards = 25

    public static func analyze(_ rounds: [[Scorecard.Hole]]) -> ApproachProximityReport {
        let count = (maxYards - minYards) / stepYards
        var feet = [[Double]](repeating: [], count: count)
        var greens = [Int](repeating: 0, count: count)
        for hole in rounds.joined() {
            guard let steps = StrokesGained.steps(for: hole)?.steps else { continue }
            for step in steps where step.category == .approach {
                guard let end = step.endYards, let index = index(forYards: step.startYards) else { continue }
                feet[index].append(end * StrokesGained.feetPerYard)
                if end == 0 || step.endLie == .green { greens[index] += 1 }
            }
        }
        let buckets = (0..<count).map { index in
            let values = feet[index]
            return ApproachBucket(fromYards: minYards + index * stepYards,
                                  toYards: minYards + (index + 1) * stepYards,
                                  shots: values.count,
                                  averageFeet: values.isEmpty ? nil : values.reduce(0, +) / Double(values.count),
                                  greens: greens[index])
        }
        return ApproachProximityReport(buckets: buckets)
    }

    /// The band a starting distance falls in, or nil outside 50 to 200 yards.
    static func index(forYards yards: Double) -> Int? {
        guard yards >= Double(minYards), yards < Double(maxYards) else { return nil }
        return Int((yards - Double(minYards)) / Double(stepYards))
    }
}
