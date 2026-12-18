import Foundation

/// The kind of club head, for drawing the right face shape behind an
/// impact location.
public enum ClubFaceKind: String, Sendable, CaseIterable {
    case driver, wood, hybrid, iron, wedge, putter

    /// From TrackMan's club name, like "Driver", "3Wood", "4Hybrid",
    /// "7Iron", "PitchingWedge" or "Putter". Unknown names draw an iron.
    public init(club: String?) {
        let name = (club ?? "").lowercased()
        if name.contains("putter") { self = .putter }
        else if name.contains("driver") { self = .driver }
        else if name.contains("wood") { self = .wood }
        else if name.contains("hybrid") || name.contains("rescue") { self = .hybrid }
        else if name.contains("wedge") { self = .wedge }
        else { self = .iron }
    }

    /// Hitting area, millimeters across (heel to toe) and tall. Rough
    /// sizes of modern heads, enough to put a strike in context.
    public var faceSize: (width: Double, height: Double) {
        switch self {
        case .driver: return (100, 56)
        case .wood: return (84, 40)
        case .hybrid: return (76, 38)
        case .iron: return (74, 46)
        case .wedge: return (72, 52)
        case .putter: return (100, 26)
        }
    }
}

/// Where the ball met the face, in millimeters from the center. Positive
/// `toe` is toward the toe, negative toward the heel; positive `high` is
/// above center. Signs follow the deep dive's strike map.
public struct FaceStrike: Sendable, Equatable {
    public let toe: Double
    public let high: Double

    /// Strikes within this many mm of center, both ways, count as centered.
    public static let centeredWithin = 5.0

    public init(toe: Double, high: Double) {
        self.toe = toe
        self.high = high
    }

    /// From TrackMan's impact offset and height (meters). Nil unless both
    /// were measured.
    public init?(impactOffset: Double?, impactHeight: Double?) {
        guard let impactOffset, let impactHeight else { return nil }
        self.init(toe: impactOffset * 1000, high: impactHeight * 1000)
    }

    public var isCentered: Bool {
        abs(toe) <= Self.centeredWithin && abs(high) <= Self.centeredWithin
    }

    /// "6 mm toward the toe, 3 mm low", or "Center of the face".
    public var summary: String {
        var parts: [String] = []
        let across = Int(abs(toe).rounded())
        let upDown = Int(abs(high).rounded())
        if across >= 1 { parts.append("\(across) mm toward the \(toe > 0 ? "toe" : "heel")") }
        if upDown >= 1 { parts.append("\(upDown) mm \(high > 0 ? "high" : "low")") }
        return parts.isEmpty ? "Center of the face" : parts.joined(separator: ", ")
    }

    /// What this miss usually does to a right-hander's shot, or nil for a
    /// centered strike. Gear effect on woods turns toe hits left and heel
    /// hits right; on irons an off-center hit mostly costs ball speed.
    public func effect(on kind: ClubFaceKind) -> String? {
        guard !isCentered else { return nil }
        var notes: [String] = []
        let gearEffect = kind == .driver || kind == .wood || kind == .hybrid
        if abs(toe) > Self.centeredWithin {
            if gearEffect {
                notes.append(toe > 0 ? "Toe strikes add draw spin and launch a touch lower." : "Heel strikes add fade spin and tend to start right.")
            } else if kind != .putter {
                notes.append("Off-center \(toe > 0 ? "toe" : "heel") strikes cost ball speed and carry.")
            } else {
                notes.append("Off-center putts lose speed and come up short.")
            }
        }
        if abs(high) > Self.centeredWithin, kind != .putter {
            if gearEffect {
                notes.append(high > 0 ? "High on the face launches higher with less spin." : "Low on the face launches lower with more spin.")
            } else {
                notes.append(high > 0 ? "High on the face flies weaker and higher." : "Low on the face, near the leading edge, comes out thin and low.")
            }
        }
        return notes.isEmpty ? nil : notes.joined(separator: " ")
    }
}

/// How a set of strikes sits on the face: how many were centered, where
/// they land on average, and how widely they scatter around that average.
public struct FaceStrikeSpread: Sendable, Equatable {
    public let count: Int
    /// Strikes within `FaceStrike.centeredWithin` of center both ways.
    public let centered: Int
    /// The mean strike: where the strikes land on average.
    public let average: FaceStrike
    /// Standard deviation heel to toe and up and down, mm. About two
    /// thirds of strikes land within this distance of the average.
    public let spreadToe: Double
    public let spreadHigh: Double
    /// Mean straight-line distance from the center of the face, mm.
    public let averageMiss: Double

    /// Nil for no strikes.
    public init?(_ strikes: [FaceStrike]) {
        guard !strikes.isEmpty else { return nil }
        let n = Double(strikes.count)
        count = strikes.count
        centered = strikes.filter(\.isCentered).count
        let toe = strikes.map(\.toe).reduce(0, +) / n
        let high = strikes.map(\.high).reduce(0, +) / n
        average = FaceStrike(toe: toe, high: high)
        func deviation(_ values: [Double], mean: Double) -> Double {
            guard values.count > 1 else { return 0 }
            let squares = values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +)
            return (squares / Double(values.count - 1)).squareRoot()
        }
        spreadToe = deviation(strikes.map(\.toe), mean: toe)
        spreadHigh = deviation(strikes.map(\.high), mean: high)
        averageMiss = strikes.map { ($0.toe * $0.toe + $0.high * $0.high).squareRoot() }.reduce(0, +) / n
    }

    /// Radius of the 1-sigma circle around the average strike, mm: the
    /// root of both spreads squared together. For an even, round scatter
    /// about 63% of strikes land inside it.
    public var sigmaRadius: Double { (spreadToe * spreadToe + spreadHigh * spreadHigh).squareRoot() }

    public var centeredShare: Double { Double(centered) / Double(count) }

    /// "45% centered".
    public var headline: String { "\(Int((centeredShare * 100).rounded()))% centered" }

    /// A one-word read of the strike pattern, from the average miss.
    public var grade: String {
        switch averageMiss {
        case ..<7: return "Tight"
        case ..<12: return "Fair"
        default: return "Scattered"
        }
    }

    /// "9 of 20 centered. On average 4 mm toward the toe, 2 mm low; most
    /// strikes land within 8 mm heel to toe and 5 mm up and down of that."
    public var summary: String {
        let where_ = average.summary == "Center of the face" ? "on average right at the center" : "on average \(average.summary)"
        var text = "\(centered) of \(count) centered, \(where_)."
        if count > 2 {
            let across = Int(spreadToe.rounded()), upDown = Int(spreadHigh.rounded())
            text += " Most strikes land within \(across) mm heel to toe and \(upDown) mm up and down of that."
        }
        return text
    }
}
