import Foundation

/// Prompts about a single shot, next to the golfer's usual numbers with that
/// club. Distances are in yards and speeds in mph, as the app shows them.
/// Dates, course names, shot positions and TrackMan ids are left out: they
/// don't help an answer, and the text goes to an app we know nothing about.
public enum ShotPrompt {
    public static let templates = [
        PromptDraft.Template(id: "explain", title: "Explain it", request: """
            You are a golf coach. Explain the golf shot below in plain language: what the club did at impact, \
            why the ball flew the way it did, and what stands out next to my usual numbers. \
            Use only the numbers given, and say so when they can't answer something.
            """),
        PromptDraft.Template(id: "practice", title: "What to practice", request: """
            You are a golf coach. From the golf shot below and my usual numbers with this club, pick the one thing \
            most worth practicing. Give me two drills for it, and a number to watch in each. \
            One shot can be a fluke, so put more weight on my usual numbers. Ask me first if you need to know more.
            """),
        PromptDraft.Template(id: "own", title: "Your question", request: "My question about the golf shot below: "),
    ]

    /// A practice shot. `others` are the golfer's other practice shots with
    /// the same club, without this one.
    public static func practice(id: String, shot: ShotRecord, others: [ShotRecord]) -> PromptDraft {
        draft(id: id, intro: ["\(ClubMetrics.label(shot.club)), a practice shot."], values: shot, others: others, othersNoun: "other practice shot")
    }

    /// The shot at `index` of the hole's shots in the order played, or nil
    /// when there is none. `others` are practice shots with the same club.
    public static func course(id: String, hole: Scorecard.Hole, index: Int, others: [ShotRecord]) -> PromptDraft? {
        let shots = (hole.shots ?? []).sorted { ($0.shotNumber ?? 0) < ($1.shotNumber ?? 0) }
        guard shots.indices.contains(index) else { return nil }
        let shot = shots[index]
        let number = shot.shotNumber ?? index + 1

        var first = (shot.club.map(ClubMetrics.label) ?? "Club not recorded") + ", shot \(number) on a "
        first += hole.par.map { "par \($0)" } ?? "hole"
        if let meters = hole.distance, meters > 0 { first += " of \(CoachContext.whole(Units.yards(fromMeters: meters))) yd" }
        var intro = [first + ", played in a round."]

        // The map already works out where each ball started and finished.
        let layout = HoleMap.layout(for: hole)
        let placed = layout.flatMap { $0.shots.indices.contains(index) ? $0.shots[index] : nil }
        var from = shot.launchLie.map { "Hit from: \(Metrics.kindLabel($0).lowercased())" }
        if let placed, let layout {
            from = (from ?? "Hit from") + ", about \(distance(yards: placed.start.distance(to: layout.pin))) from the pin"
        }
        if let from { intro.append(from + ".") }
        if placed?.holed == true || Lie.isHoled(shot.finalLie) {
            intro.append("Finished: in the hole.")
        } else {
            let to = [shot.finalLie.map { Metrics.kindLabel($0).lowercased() },
                      placed?.toPinYards.map { "about \(distance(yards: $0)) from the pin" }].compactMap { $0 }
            if !to.isEmpty { intro.append("Finished: \(to.joined(separator: ", ")).") }
        }
        return draft(id: id, intro: intro, values: ShotRecord(holeShot: shot), others: others,
                     othersNoun: "practice shot")
    }

    // MARK: - The data

    private static func draft(id: String, intro: [String], values shot: ShotRecord, others: [ShotRecord],
                              othersNoun: String) -> PromptDraft {
        var lines = ["MY SHOT"] + intro
        if others.isEmpty {
            lines.append("I have no \(othersNoun)s with this club to compare with.")
        } else {
            lines.append("\"Usual\" is the average of my \(others.count) \(othersNoun)\(others.count == 1 ? "" : "s") with this club over about 90 days"
                         + (others.count > 1 ? ", ± the standard deviation." : "."))
        }
        lines.append("")

        var missing: [String] = []
        for metric in ShotMetric.allCases {
            guard let value = shot.value(metric) else {
                missing.append(metric.label.lowercased())
                continue
            }
            var line = "- \(metric.label): \(describe(value, metric))"
            if let usual = CoachContext.stats(others, metric) {
                line += " (usual \(describe(usual.mean, metric))"
                if usual.count > 1 { line += " ± \(number(usual.sd, metric))" }
                line += ")"
            }
            lines.append(line)
        }
        if !missing.isEmpty { lines.append("Not measured on this shot: \(missing.joined(separator: ", ")).") }

        lines.append("")
        lines.append("Left and right are as seen from behind the ball, looking at the target. "
                     + "In-to-out, open and closed are for a right-handed golfer. "
                     + "A launch monitor measured the numbers.")
        return PromptDraft(id: id, templates: templates, data: lines.joined(separator: "\n"))
    }

    /// The value with its side in words, since every AI reads signs its own way.
    static func describe(_ value: Double, _ metric: ShotMetric) -> String {
        guard let words = sides(metric) else { return number(value, metric) }
        let size = number(abs(value), metric)
        // Nothing left after rounding, so it has no side.
        guard size != number(0, metric) else { return size }
        return "\(size) \(value > 0 ? words.positive : words.negative)"
    }

    private static func sides(_ metric: ShotMetric) -> (positive: String, negative: String)? {
        switch metric {
        case .clubPath: return ("in-to-out", "out-to-in")
        case .faceAngle, .faceToPath: return ("open", "closed")
        case .attackAngle: return ("up", "down")
        case .launchDirection, .spinAxis, .carrySide, .totalSide, .curve: return ("right", "left")
        case .impactOffset: return ("toward the toe", "toward the heel")
        case .impactHeight: return ("high", "low")
        default: return nil
        }
    }

    private static func number(_ value: Double, _ metric: ShotMetric) -> String {
        let text = CoachContext.fixed(value, metric.precision)
        switch metric.unit {
        case "": return text
        case "°": return text + "°"
        default: return text + " " + metric.unit
        }
    }

    /// Feet once the ball is close, yards otherwise, as the hole page shows it.
    private static func distance(yards: Double) -> String {
        yards < 20 ? "\(CoachContext.whole(yards * 3)) ft" : "\(CoachContext.whole(yards)) yd"
    }
}

private extension ShotRecord {
    /// A course shot's numbers. The session and date aren't known here and
    /// aren't used.
    init(holeShot shot: Scorecard.HoleShot) {
        let m = shot.measurement
        let pairs: [(ShotMetric, Double?)] = [
            (.clubSpeed, m?.clubSpeed), (.ballSpeed, m?.ballSpeed), (.smashFactor, m?.smashFactor),
            (.attackAngle, m?.attackAngle), (.clubPath, m?.clubPath), (.faceAngle, m?.faceAngle),
            (.faceToPath, m?.faceToPath), (.dynamicLoft, m?.dynamicLoft), (.launchAngle, m?.launchAngle),
            (.launchDirection, m?.launchDirection), (.spinRate, m?.spinRate), (.spinAxis, m?.spinAxis),
            (.carry, m?.carry), (.total, m?.total ?? shot.total), (.carrySide, m?.carrySide), (.curve, m?.curve),
            (.maxHeight, m?.maxHeight), (.impactOffset, m?.impactOffset), (.impactHeight, m?.impactHeight),
        ]
        var values: [ShotMetric: Double] = [:]
        for (metric, value) in pairs { values[metric] = value }
        self.init(sessionID: "", date: .distantPast, club: shot.club ?? "", values: values)
    }
}
