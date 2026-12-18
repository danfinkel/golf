import Foundation

/// The two-line read at the top of a round: where the strokes went, and how
/// the round compares with the player's usual. Code picks the insight and
/// every number; the on-device model may reword it, but only with these
/// numbers (see `usesOnlyKnownNumbers`).
public struct RoundInsight: Sendable, Equatable {
    /// The main finding, usually where the most strokes were lost.
    public let headline: String
    /// The score against the player's usual, and the best part of the round.
    public let detail: String
    /// Everything the lines were written from, for the model to reword.
    public let facts: [String]

    public init(headline: String, detail: String, facts: [String]) {
        self.headline = headline
        self.detail = detail
        self.facts = facts
    }
}

public enum RoundInsights {
    /// Fewer followed holes than this and strokes gained is too thin to
    /// single out one part of the game.
    static let minimumHoles = 6
    /// A part of the game within this many strokes of the baseline is "even".
    static let evenStrokes = 0.3

    /// The insight for `round`, measured against `level` (the baseline the
    /// player picked in Settings) and their other recent rounds. Nil when the
    /// round has no score.
    public static func make(_ round: RoundFacts, baseline: [RoundFacts],
                            against level: StrokesBaselineLevel = .tour) -> RoundInsight? {
        guard let gross = round.grossScore else { return nil }
        let others = baseline.filter { $0.id != round.id }
        let report = StrokesGained.analyze([round.holes], against: level)
        var facts: [String] = []

        let holesPlayed = round.holesPlayed ?? round.holes.count
        facts.append("Score \(gross)" + (round.toPar.map { " (\(RoundMetrics.toParLabel($0)) to par)" } ?? "")
                     + " over \(holesPlayed) holes.")

        // Line one: where the strokes went.
        let headline: String
        if report.holes >= minimumHoles {
            facts.append("Strokes gained vs \(level.phrase) on the \(report.holes) holes TrackMan followed: "
                         + report.categories.filter { $0.shots > 0 }
                            .map { "\($0.category.title.lowercased()) \(CoachContext.signed($0.strokes))" }
                            .joined(separator: ", ")
                         + (report.penaltyStrokes > 0 ? ", \(report.penaltyStrokes) penalty strokes" : "") + ".")
            headline = strokesHeadline(round, report: report, level: level, facts: &facts)
        } else {
            headline = statsHeadline(round, others: others, facts: &facts)
        }

        // Line two: against the player's usual, and the bright spot.
        var parts: [String] = []
        if let usual = usualScore(holes: holesPlayed, in: others) {
            let difference = Double(gross) - usual
            let rounded = Int(difference.magnitude.rounded())
            let usualText = CoachContext.one(usual)
            if rounded == 0 {
                parts.append("You shot \(gross), right on your recent average of \(usualText)")
            } else {
                parts.append("You shot \(gross), \(rounded) \(rounded == 1 ? "stroke" : "strokes") "
                             + (difference < 0 ? "better" : "worse") + " than your recent average of \(usualText)")
            }
            facts.append("Recent \(holesPlayed)-hole average \(usualText).")
        }
        if report.holes >= minimumHoles, let best = report.strongest, best.strokes > evenStrokes,
           best.category != report.weakest?.category {
            parts.append("\(best.category.title.lowercased()) was your best part, gaining \(CoachContext.one(best.strokes))")
        } else if let mix = brightSpot(round) {
            parts.append(mix)
            facts.append("Scoring: \(CoachContext.scoringMix(round) ?? mix).")
        }
        let detail = parts.isEmpty ? "" : sentence(parts.joined(separator: "; "))
        return RoundInsight(headline: headline, detail: detail, facts: facts)
    }

    // MARK: - Strokes gained

    static func strokesHeadline(_ round: RoundFacts, report: StrokesReport, level: StrokesBaselineLevel,
                                facts: inout [String]) -> String {
        let vs = "vs \(level.phrase)"
        let penalties = Double(report.penaltyStrokes)
        guard let worst = report.weakest else { return "TrackMan followed \(report.holes) holes of this round." }

        if penalties >= 2, penalties > -worst.strokes {
            return "Penalties cost you the most: \(report.penaltyStrokes) penalty strokes."
        }
        if worst.strokes > -evenStrokes {
            let best = report.strongest.map { ", led by \($0.category.title.lowercased()) at +\(CoachContext.one($0.strokes))" } ?? ""
            return "Every part of your game held its own \(vs)\(best)."
        }
        let lost = CoachContext.one(-worst.strokes)
        var text = "\(noun(worst.category)) cost you \(lost) strokes \(vs)"
        if let band = worstBand(worst.category, holes: round.holes, handicap: level.handicap, total: worst.strokes) {
            text += ", mostly from \(band.label)"
            facts.append("\(worst.category.title) lost \(CoachContext.one(-band.strokes)) of those strokes from \(band.label) (\(band.shots) shots).")
        }
        return text + "."
    }

    static func noun(_ category: StrokeCategory) -> String {
        switch category {
        case .driving: return "Driving"
        case .approach: return "Approach shots"
        case .shortGame: return "Your short game"
        case .putting: return "Putting"
        }
    }

    struct Band: Equatable {
        let label: String
        let strokes: Double
        let shots: Int
    }

    /// The distance band that lost most of `category`'s strokes, when one
    /// band holds at least half the loss. Driving has no bands.
    static func worstBand(_ category: StrokeCategory, holes: [Scorecard.Hole], handicap: Double, total: Double) -> Band? {
        guard category != .driving, total < 0 else { return nil }
        var bands: [String: (strokes: Double, shots: Int)] = [:]
        for hole in holes {
            guard case let .followed(steps, _, _, _, _) = StrokesGained.follow(hole, handicap: handicap) else { continue }
            for step in steps where step.category == category {
                let label = bandLabel(category, yards: step.startYards)
                bands[label, default: (0, 0)].strokes += step.gained
                bands[label, default: (0, 0)].shots += 1
            }
        }
        guard let worst = bands.min(by: { ($0.value.strokes, $0.key) < ($1.value.strokes, $1.key) }),
              worst.value.strokes <= total / 2 else { return nil }
        return Band(label: worst.key, strokes: worst.value.strokes, shots: worst.value.shots)
    }

    static func bandLabel(_ category: StrokeCategory, yards: Double) -> String {
        switch category {
        case .approach:
            switch yards {
            case ..<100: return "inside 100 yards"
            case ..<150: return "100 to 150 yards"
            case ..<200: return "150 to 200 yards"
            default: return "200+ yards"
            }
        case .shortGame: return yards < 20 ? "inside 20 yards" : "20 to 50 yards"
        case .putting:
            let feet = yards * StrokesGained.feetPerYard
            switch feet {
            case ..<5: return "inside 5 feet"
            case ..<10: return "5 to 10 feet"
            case ..<20: return "10 to 20 feet"
            default: return "20+ feet"
            }
        case .driving: return "the tee"
        }
    }

    // MARK: - Without strokes gained

    /// When TrackMan didn't follow enough holes: the stat furthest from the
    /// player's usual, or the scorecard itself.
    static func statsHeadline(_ round: RoundFacts, others: [RoundFacts], facts: inout [String]) -> String {
        let holes = Double(round.holesPlayed ?? round.holes.count)
        let usual = CoachContext.RoundAverages(others)
        if holes > 0, !others.isEmpty {
            // Each difference in strokes (or near enough) per round.
            var candidates: [(cost: Double, text: String)] = []
            if let putts = round.putts, let perHole = usual.puttsPerHole {
                let usualPutts = perHole * holes
                candidates.append((Double(putts) - usualPutts,
                                   "You took \(putts) putts, against your usual \(CoachContext.whole(usualPutts))."))
            }
            if let gir = round.greensInRegulation, let share = usual.girShare {
                let usualGreens = share * holes
                // A missed green costs about half a stroke.
                candidates.append(((usualGreens - Double(gir)) * 0.5,
                                   "You hit \(gir) greens, against your usual \(CoachContext.whole(usualGreens))."))
            }
            if let hit = round.fairwaysHit, let share = usual.fairwayShare {
                let chances = hit + (round.fairwaysLeft ?? 0) + (round.fairwaysRight ?? 0)
                if chances > 0 {
                    let usualHit = share * Double(chances)
                    candidates.append(((usualHit - Double(hit)) * 0.3,
                                       "You hit \(hit) of \(chances) fairways, against your usual \(CoachContext.whole(usualHit))."))
                }
            }
            if let worst = candidates.max(by: { $0.cost < $1.cost }), worst.cost >= 1 {
                facts.append(worst.text)
                return worst.text
            }
        }
        let doubles = (round.doubleBogeys ?? 0) + (round.triplesOrWorse ?? 0)
        if doubles >= 2 {
            let text = "\(doubles) double bogeys or worse did the most damage."
            facts.append(text)
            return text
        }
        if let gir = round.greensInRegulation, let putts = round.putts {
            let text = "You hit \(gir) greens in regulation and took \(putts) putts."
            facts.append(text)
            return text
        }
        return "TrackMan didn't follow enough shots to say where the strokes went."
    }

    /// Birdies, or failing that a clean card, for the second line.
    static func brightSpot(_ round: RoundFacts) -> String? {
        let birdies = (round.birdies ?? 0) + (round.eagles ?? 0)
        if birdies > 0 { return "\(birdies) \(birdies == 1 ? "birdie" : "birdies") on the card" }
        let pars = round.pars ?? 0
        if pars > 0 { return "\(pars) \(pars == 1 ? "par" : "pars") on the card" }
        return nil
    }

    /// The player's average score for rounds of this length; nil with fewer
    /// than three to go on.
    static func usualScore(holes: Int, in rounds: [RoundFacts]) -> Double? {
        let scores = rounds.filter { $0.holesPlayed == holes }.compactMap(\.grossScore)
        guard scores.count >= 3 else { return nil }
        return Double(scores.reduce(0, +)) / Double(scores.count)
    }

    static func sentence(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst() + "."
    }

    // MARK: - Checking a rewrite

    /// True when every number in `text` appears in the insight, so a model's
    /// rewording can't slip in a number code didn't compute.
    public static func usesOnlyKnownNumbers(_ text: String, insight: RoundInsight) -> Bool {
        let known = Set(numbers(in: ([insight.headline, insight.detail] + insight.facts).joined(separator: " ")))
        return numbers(in: text).allSatisfy(known.contains)
    }

    /// The numbers in `text` as values, so "91" matches "91.0".
    static func numbers(in text: String) -> [Double] {
        var found: [Double] = []
        var current = ""
        for character in text + " " {
            if character.isNumber || (character == "." && !current.isEmpty) {
                current.append(character)
            } else if !current.isEmpty {
                if let value = Double(current.hasSuffix(".") ? String(current.dropLast()) : current) { found.append(value) }
                current = ""
            }
        }
        return found
    }
}
