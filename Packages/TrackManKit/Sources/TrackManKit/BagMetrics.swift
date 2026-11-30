import Foundation

/// One club in the bag, from practice shots, in display units (yards, mph).
public struct BagClub: Sendable, Equatable, Identifiable {
    public let club: String
    public let shots: Int
    public let medianCarry: Double
    /// Middle half of carries: 25th to 75th percentile.
    public let lowCarry: Double
    public let highCarry: Double
    public let carrySpread: Double
    public let medianTotal: Double?
    public let ballSpeed: Double?
    /// Left/right spread (standard deviation of carry side), yards.
    public let sideSpread: Double?
    public var id: String { club }
    public var label: String { ClubMetrics.label(club) }
}

/// The distance between two neighbouring clubs, longer club first.
public struct BagGap: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable { case overlap, tight, good, wide }
    public let longer: String
    public let shorter: String
    /// Median carry difference, yards.
    public let yards: Double
    /// True when the middle halves of the two clubs' carries overlap.
    public let rangesOverlap: Bool
    public var id: String { longer + ">" + shorter }

    public var kind: Kind {
        if yards < BagMetrics.tightGap { return rangesOverlap ? .overlap : .tight }
        return yards > BagMetrics.wideGap ? .wide : .good
    }
}

public struct BagReport: Sendable, Equatable {
    public let clubs: [BagClub]
    public let gaps: [BagGap]
    public var leastConsistent: BagClub? {
        clubs.max { $0.carrySpread / max($0.medianCarry, 1) < $1.carrySpread / max($1.medianCarry, 1) }
    }
    public var tightest: BagGap? { gaps.min { $0.yards < $1.yards } }
    public var widest: BagGap? { gaps.max { $0.yards < $1.yards } }
}

public enum BagMetrics {
    /// Fewer shots than this and a club is left out as noise.
    public static let minimumShots = 5
    /// Gaps under this many yards are too close together.
    public static let tightGap = 7.0
    /// Gaps over this many yards leave a hole in the bag.
    public static let wideGap = 20.0

    public static func isPutter(_ club: String) -> Bool {
        club.localizedCaseInsensitiveContains("putter")
    }

    /// Clubs longest first with the gaps between them.
    public static func report(_ shots: [ShotRecord], minimumShots: Int = minimumShots) -> BagReport {
        let clubs = Dictionary(grouping: shots.filter { !isPutter($0.club) && $0.club != "Unknown" }, by: \.club)
            .compactMap { club, group -> BagClub? in
                let carries = group.compactMap { $0.value(.carry) }.filter { $0 > 0 }.sorted()
                guard carries.count >= minimumShots else { return nil }
                let totals = group.compactMap { $0.value(.total) }.filter { $0 > 0 }.sorted()
                let speeds = group.compactMap { $0.value(.ballSpeed) }
                let sides = group.compactMap { $0.value(.carrySide) }
                let low = Analysis.percentile(carries, 0.25)
                let high = Analysis.percentile(carries, 0.75)
                return BagClub(
                    club: club, shots: carries.count,
                    medianCarry: Analysis.percentile(carries, 0.5),
                    lowCarry: low, highCarry: high, carrySpread: high - low,
                    medianTotal: totals.isEmpty ? nil : Analysis.percentile(totals, 0.5),
                    ballSpeed: speeds.isEmpty ? nil : speeds.reduce(0, +) / Double(speeds.count),
                    sideSpread: standardDeviation(sides)
                )
            }
            .sorted { $0.medianCarry > $1.medianCarry }
        let gaps = zip(clubs, clubs.dropFirst()).map { longer, shorter in
            BagGap(longer: longer.club, shorter: shorter.club,
                   yards: longer.medianCarry - shorter.medianCarry,
                   rangesOverlap: shorter.highCarry >= longer.lowCarry)
        }
        return BagReport(clubs: clubs, gaps: gaps)
    }

    static func standardDeviation(_ values: [Double]) -> Double? {
        guard values.count > 1 else { return nil }
        let mean = values.reduce(0, +) / Double(values.count)
        return (values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(values.count - 1)).squareRoot()
    }
}
