import Foundation

/// What a simulator practice session was. TrackMan labels them all
/// "Simulator", so the app assumes target practice and lets the golfer
/// say otherwise.
public enum SimulatorTheme: String, CaseIterable, Sendable {
    case targetPractice = "Target practice"
    case other = "Simulator"

    public var label: String { rawValue }

    public static func isSimulator(typename: String, kind: String?) -> Bool {
        kind == "SIMULATOR" || typename == "SimulatorSessionActivity"
    }
}

/// One shot of a target practice session. Distances are meters, right positive.
public struct TargetShot: Sendable, Equatable, Identifiable {
    public let id: String
    public let club: String
    public let total: Double?
    public let totalSide: Double?

    public init(id: String, club: String, total: Double?, totalSide: Double?) {
        self.id = id
        self.club = club
        self.total = total
        self.totalSide = totalSide
    }
}

/// Consecutive shots at one pin. TrackMan doesn't save the pin distance, so
/// the golfer enters it. Kept by its first shot, so it survives a re-sync.
public struct TargetBlock: Codable, Sendable, Equatable, Identifiable {
    public let firstShotID: String
    public var pinYards: Double?
    public var id: String { firstShotID }

    public init(firstShotID: String, pinYards: Double? = nil) {
        self.firstShotID = firstShotID
        self.pinYards = pinYards
    }
}

/// How the shots at one pin distance finished, in yards.
public struct TargetSummary: Sendable, Equatable, Identifiable {
    public let pinYards: Double
    /// In the order first used.
    public let clubs: [String]
    public let shots: Int
    /// Median distance from the pin.
    public let typicalMiss: Double
    /// Median finish past the pin (negative is short) and right of it (negative is left).
    public let medianLong: Double
    public let medianRight: Double
    public let short: Int
    public let long: Int
    public let left: Int
    public let right: Int
    /// Shots finishing within `TargetPractice.closeYards` of the pin.
    public let close: Int
    public var id: Double { pinYards }
    public var closeShare: Double { Double(close) / Double(shots) }
}

public enum TargetPractice {
    /// About the radius of a green.
    public static let closeYards = 10.0
    /// Pin distances the app accepts, yards.
    public static let pinRange = 10.0...500.0

    /// A new block each time the club changes. `shots` are in the order hit.
    public static func automaticBlocks(_ shots: [TargetShot]) -> [TargetBlock] {
        var blocks: [TargetBlock] = []
        var club: String?
        for shot in shots where shot.club != club {
            blocks.append(TargetBlock(firstShotID: shot.id))
            club = shot.club
        }
        return blocks
    }

    /// Each block with its shots. Blocks whose first shot is gone are
    /// dropped, and shots before the first block get one of their own.
    public static func group(_ shots: [TargetShot], into blocks: [TargetBlock]) -> [(block: TargetBlock, shots: [TargetShot])] {
        let starts = Dictionary(blocks.map { ($0.firstShotID, $0) }, uniquingKeysWith: { first, _ in first })
        var result: [(block: TargetBlock, shots: [TargetShot])] = []
        for shot in shots {
            if let block = starts[shot.id] {
                result.append((block, [shot]))
            } else if result.isEmpty {
                result.append((TargetBlock(firstShotID: shot.id), [shot]))
            } else {
                result[result.count - 1].shots.append(shot)
            }
        }
        return result
    }

    /// Starts a new block at `shotID`, for when the pin moved but the club didn't.
    public static func split(_ blocks: [TargetBlock], at shotID: String, shots: [TargetShot]) -> [TargetBlock] {
        guard !blocks.contains(where: { $0.firstShotID == shotID }) else { return blocks }
        return group(shots, into: blocks + [TargetBlock(firstShotID: shotID)]).map(\.block)
    }

    /// Joins a block onto the one before it, which keeps its pin.
    public static func join(_ blocks: [TargetBlock], removing id: String, shots: [TargetShot]) -> [TargetBlock] {
        group(shots, into: blocks.filter { $0.id != id }).map(\.block)
    }

    /// Results per pin distance, nearest first. Blocks without a pin and
    /// shots without a measured finish are left out. TrackMan doesn't say
    /// where the pin was, so it's taken to be straight ahead.
    public static func summaries(_ shots: [TargetShot], blocks: [TargetBlock]) -> [TargetSummary] {
        var byPin: [Double: [TargetShot]] = [:]
        for (block, blockShots) in group(shots, into: blocks) {
            guard let pin = block.pinYards, pinRange.contains(pin) else { continue }
            byPin[pin, default: []] += blockShots
        }
        return byPin.compactMap { pin, shots in
            var clubs: [String] = []
            var misses: [(long: Double, right: Double)] = []
            for shot in shots {
                guard let total = shot.total, let side = shot.totalSide, total.isFinite, side.isFinite else { continue }
                if !clubs.contains(shot.club) { clubs.append(shot.club) }
                // Total runs straight from the tee to the ball, so take the
                // part of it along the line to the pin.
                let ahead = max(0, total * total - side * side).squareRoot()
                misses.append((Units.yards(fromMeters: ahead) - pin, Units.yards(fromMeters: side)))
            }
            guard !misses.isEmpty else { return nil }
            let distances = misses.map { hypot($0.long, $0.right) }
            return TargetSummary(
                pinYards: pin, clubs: clubs, shots: misses.count,
                typicalMiss: median(distances),
                medianLong: median(misses.map(\.long)), medianRight: median(misses.map(\.right)),
                short: misses.filter { $0.long < 0 }.count, long: misses.filter { $0.long > 0 }.count,
                left: misses.filter { $0.right < 0 }.count, right: misses.filter { $0.right > 0 }.count,
                close: distances.filter { $0 <= closeYards }.count)
        }
        .sorted { $0.pinYards < $1.pinYards }
    }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}
