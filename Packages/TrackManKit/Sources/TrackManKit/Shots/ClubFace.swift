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
