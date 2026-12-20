import Foundation

/// What the app knows about a course from a round's scorecard: its name,
/// the tees played, and each hole's par, length and stroke index. The
/// course summary is written from this alone, so it never claims anything
/// the scorecard doesn't show. TrackMan doesn't send a hole's shape or
/// hazards, so the summary says nothing about them.
public struct CourseProfile: Sendable, Equatable {
    public struct Hole: Sendable, Equatable {
        public let number: Int
        public let par: Int
        /// Nil when TrackMan sent no length.
        public let yards: Int?
        /// 1 is the hardest hole. Nil when TrackMan sent none.
        public let strokeIndex: Int?

        public init(number: Int, par: Int, yards: Int?, strokeIndex: Int?) {
            self.number = number
            self.par = par
            self.yards = yards
            self.strokeIndex = strokeIndex
        }
    }

    public let name: String
    public let tee: String?
    public let holes: [Hole]

    /// The course's scorecard holes, in order. Nil without a course name or
    /// any hole with a par.
    public init?(courseName: String?, teeName: String?, holes: [Scorecard.Hole]) {
        let name = Self.clean(courseName)
        guard !name.isEmpty else { return nil }
        var seen = Set<Int>()
        let parsed: [Hole] = holes.enumerated().compactMap { offset, hole in
            guard let par = hole.par, par >= 3, par <= 6 else { return nil }
            let number = hole.holeNumber ?? offset + 1
            guard seen.insert(number).inserted else { return nil }
            let yards = hole.distance.flatMap { $0 > 0 ? Int(Units.yards(fromMeters: $0).rounded()) : nil }
            return Hole(number: number, par: par, yards: yards, strokeIndex: hole.strokeIndex.flatMap { $0 > 0 ? $0 : nil })
        }
        guard !parsed.isEmpty else { return nil }
        self.name = name
        let tee = Self.clean(teeName)
        self.tee = tee.isEmpty ? nil : tee
        self.holes = parsed.sorted { $0.number < $1.number }
    }

    /// The same course under small differences in spelling, so every round
    /// there shares one summary: "Pine Hills  GC" and "pine hills gc" match.
    public var key: String { Self.key(for: name) }

    public static func key(for courseName: String) -> String {
        clean(courseName).lowercased()
    }

    public var par: Int { holes.reduce(0) { $0 + $1.par } }

    /// The total length, when every hole has one.
    public var yards: Int? {
        let lengths = holes.compactMap(\.yards)
        return lengths.count == holes.count ? lengths.reduce(0, +) : nil
    }

    // MARK: - Summary

    /// Every fact the summary may use, one per line, for the model to reword.
    public var facts: [String] {
        var facts = ["Course: \(name)", "\(holes.count) holes, par \(par)"]
        if let yards {
            facts.append("\(Self.grouped(yards)) yards\(tee.map { " from the \($0) tees" } ?? "")")
        }
        facts.append(mixLine)
        if holes.count == 18 {
            let front = Array(holes.prefix(9)), back = Array(holes.suffix(9))
            facts.append("Front nine par \(front.reduce(0) { $0 + $1.par })\(nineYards(front)); back nine par \(back.reduce(0) { $0 + $1.par })\(nineYards(back))")
        }
        let measured = holes.filter { $0.yards != nil }
        if let longest = measured.max(by: { $0.yards! < $1.yards! }) {
            facts.append("Longest hole: \(describe(longest))")
        }
        if let shortest = measured.min(by: { $0.yards! < $1.yards! }) {
            facts.append("Shortest hole: \(describe(shortest))")
        }
        if let longestThree = measured.filter({ $0.par == 3 }).max(by: { $0.yards! < $1.yards! }), longestThree.yards! >= 200 {
            facts.append("Longest par 3: \(describe(longestThree))")
        }
        if let shortFour = measured.filter({ $0.par == 4 }).min(by: { $0.yards! < $1.yards! }), shortFour.yards! <= 330 {
            facts.append("Shortest par 4: \(describe(shortFour))")
        }
        if let hardest = hardestHole {
            facts.append("Hardest hole by stroke index: \(describe(hardest))")
        }
        return facts
    }

    /// The summary written by code: a sentence on the course's shape, and
    /// one on its standout holes. Shown at once, and kept when the on-device
    /// model isn't available.
    public var summary: String {
        var first = "A \(holes.count == 18 ? "" : "\(holes.count)-hole ")par-\(par) layout"
        if let yards {
            first += " playing \(Self.grouped(yards)) yards\(tee.map { " from the \($0) tees" } ?? "")"
        }
        first += ", with \(mixLine)."

        var standouts: [String] = []
        let measured = holes.filter { $0.yards != nil }
        let longest = measured.max(by: { $0.yards! < $1.yards! })
        if let longest {
            standouts.append("the longest is the \(Self.ordinal(longest.number)), a \(longest.yards!)-yard par \(longest.par)")
        }
        if let hardest = hardestHole, hardest != longest {
            standouts.append("the hardest by stroke index is the \(Self.ordinal(hardest.number))\(hardest.yards.map { ", \($0) yards" } ?? "")")
        }
        guard !standouts.isEmpty else { return first }
        let second = standouts.joined(separator: ", and ")
        let capitalized = second.prefix(1).uppercased() + String(second.dropFirst())
        return "\(first) \(capitalized)."
    }

    /// The scorecard as plain text, sent with a web lookup so the right
    /// course is found and its pars and lengths aren't contradicted.
    public var scorecardText: String {
        var lines = facts
        lines.append("Holes: " + holes.map { hole in
            "\(hole.number): par \(hole.par)\(hole.yards.map { ", \($0) yds" } ?? "")"
        }.joined(separator: "; "))
        return lines.joined(separator: "\n")
    }

    /// True when a model's rewording uses only numbers from the facts, so it
    /// hasn't invented a length or a par.
    public func usesOnlyKnownNumbers(_ text: String) -> Bool {
        let known = Set(RoundInsights.numbers(in: (facts + [summary]).joined(separator: " ")))
        return RoundInsights.numbers(in: text).allSatisfy(known.contains)
    }

    // MARK: - Helpers

    private var hardestHole: Hole? {
        holes.filter { $0.strokeIndex != nil }.min { $0.strokeIndex! < $1.strokeIndex! }
    }

    /// "4 par 3s, 10 par 4s and 4 par 5s"
    private var mixLine: String {
        let parts = (3...6).compactMap { par -> String? in
            let count = holes.filter { $0.par == par }.count
            return count == 0 ? nil : "\(count) par \(par)\(count == 1 ? "" : "s")"
        }
        guard parts.count > 1 else { return parts.first ?? "" }
        return parts.dropLast().joined(separator: ", ") + " and " + parts.last!
    }

    private func nineYards(_ nine: [Hole]) -> String {
        let lengths = nine.compactMap(\.yards)
        return lengths.count == nine.count ? ", \(Self.grouped(lengths.reduce(0, +))) yards" : ""
    }

    private func describe(_ hole: Hole) -> String {
        "the \(Self.ordinal(hole.number)), par \(hole.par)\(hole.yards.map { ", \($0) yards" } ?? "")"
    }

    static func ordinal(_ number: Int) -> String {
        let suffix: String
        switch (number % 10, number % 100) {
        case (_, 11...13): suffix = "th"
        case (1, _): suffix = "st"
        case (2, _): suffix = "nd"
        case (3, _): suffix = "rd"
        default: suffix = "th"
        }
        return "\(number)\(suffix)"
    }

    /// "6,412", the same in every locale so the number check matches.
    static func grouped(_ value: Int) -> String {
        let digits = String(value)
        var out = ""
        for (index, character) in digits.enumerated() {
            if index > 0 && (digits.count - index) % 3 == 0 { out.append(",") }
            out.append(character)
        }
        return out
    }

    private static func clean(_ text: String?) -> String {
        (text ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
