import Foundation

/// What the trends screen needs from one finished round.
public struct RoundInput: Sendable, Equatable, Identifiable {
    public let id: String
    public let date: Date
    public let holesPlayed: Int?
    public let toPar: Int?
    public let fairwaysHit: Int?
    /// Tee shots that missed the fairway left or right.
    public let fairwaysMissed: Int?
    public let greensInRegulation: Int?
    public let putts: Int?
    public let holes: [Scorecard.Hole]

    public init(id: String, date: Date, holesPlayed: Int?, toPar: Int?, fairwaysHit: Int?, fairwaysMissed: Int?,
                greensInRegulation: Int?, putts: Int?, holes: [Scorecard.Hole]) {
        self.id = id
        self.date = date
        self.holesPlayed = holesPlayed
        self.toPar = toPar
        self.fairwaysHit = fairwaysHit
        self.fairwaysMissed = fairwaysMissed
        self.greensInRegulation = greensInRegulation
        self.putts = putts
        self.holes = holes
    }

    /// Holes with a score, falling back to TrackMan's count.
    var scoredHoles: Int {
        let counted = holes.filter { ($0.grossScore ?? 0) > 0 }.count
        return counted > 0 ? counted : (holesPlayed ?? 0)
    }
}

/// The stats tracked across rounds.
public enum TrendMetric: String, CaseIterable, Sendable, Identifiable {
    case score, fairways, greens, putts
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .score: return "Score"
        case .fairways: return "Fairways"
        case .greens: return "Greens"
        case .putts: return "Putts"
        }
    }

    public var detail: String {
        switch self {
        case .score: return "Over par, per 18 holes"
        case .fairways: return "Fairways hit, % of par 4s and 5s"
        case .greens: return "Greens in regulation, % of holes"
        case .putts: return "Putts per 18 holes"
        }
    }

    /// Fairways and greens go up when you improve; score and putts go down.
    public var higherIsBetter: Bool { self == .fairways || self == .greens }
    public var isShare: Bool { self == .fairways || self == .greens }

    /// The change that counts as a real move rather than noise.
    public var meaningfulChange: Double {
        switch self {
        case .score: return 1.5
        case .fairways, .greens: return 0.06
        case .putts: return 1.0
        }
    }
}

public struct TrendPoint: Sendable, Equatable, Identifiable {
    public let roundID: String
    public let date: Date
    public let value: Double
    /// Average of this round and up to four before it.
    public let rolling: Double
    public var id: String { roundID }
}

public struct MetricTrend: Sendable, Equatable, Identifiable {
    public let metric: TrendMetric
    public let points: [TrendPoint]
    /// Weighted across the rounds (fairways and greens by chances).
    public let average: Double?
    /// The earlier and later half of the rounds, for direction.
    public let early: Double?
    public let late: Double?
    public var id: TrendMetric { metric }

    public var change: Double? {
        guard let early, let late else { return nil }
        return late - early
    }

    /// Positive when the later rounds are better.
    public var improvement: Double? { change.map { metric.higherIsBetter ? $0 : -$0 } }

    public var direction: Direction {
        guard let improvement else { return .unknown }
        if abs(improvement) < metric.meaningfulChange { return .steady }
        return improvement > 0 ? .better : .worse
    }

    public enum Direction: Sendable, Equatable { case better, worse, steady, unknown }
}

/// How one part of the game moved between the two halves of the window,
/// in strokes per 18 (positive is better).
public struct ComponentShift: Sendable, Equatable, Identifiable {
    public let label: String
    public let early: Double
    public let late: Double
    public var id: String { label }
    public var gain: Double { late - early }
}

/// Why the handicap moved, or why it didn't.
public struct HandicapStory: Sendable, Equatable {
    public static func == (a: HandicapStory, b: HandicapStory) -> Bool {
        a.verdict == b.verdict && a.startHandicap == b.startHandicap && a.endHandicap == b.endHandicap
            && a.scoringChange == b.scoringChange && a.components == b.components
            && a.usesStrokesGained == b.usesStrokesGained && a.trackedHoles == b.trackedHoles
            && a.headline == b.headline && a.body == b.body
    }

    public enum Verdict: Sendable, Equatable {
        case improved, worsened, steady, unknown
    }

    public let verdict: Verdict
    public let startHandicap: Double?
    public let endHandicap: Double?
    /// Later minus earlier scoring, over par per 18 (negative is better).
    public let scoringChange: Double?
    /// Strokes gained by part of the game, earlier half vs later half.
    public let components: [ComponentShift]
    /// True when components come from strokes gained (tracked shots);
    /// false when there were too few tracked holes to split.
    public let usesStrokesGained: Bool
    /// Holes followed tee to cup in the earlier and later halves.
    public let trackedHoles: (early: Int, late: Int)
    public let headline: String
    public let body: String

    public var handicapChange: Double? {
        guard let startHandicap, let endHandicap else { return nil }
        return endHandicap - startHandicap
    }
}

public struct TrendsReport: Sendable, Equatable {
    public let rounds: Int
    public let trends: [MetricTrend]
    public let strokes: StrokesReport
    public let story: HandicapStory

    public func trend(_ metric: TrendMetric) -> MetricTrend? { trends.first { $0.metric == metric } }
}

public enum RoundTrends {
    /// A handicap move smaller than this reads as steady.
    public static let steadyHandicap = 1.0
    /// A strokes-gained move smaller than this per 18 is noise.
    public static let meaningfulStrokes = 0.5
    /// Each half needs this many tracked holes for a strokes-gained split.
    public static let minimumHolesPerHalf = 9

    /// Trends, strokes gained and the handicap story for a set of rounds.
    /// `handicap` is the history (any order); `before` is the handicap just
    /// before the window opened, when known.
    /// `baseline` is whose game the strokes gained card is measured against.
    public static func analyze(rounds input: [RoundInput], handicap: [(date: Date, value: Double)], before: Double?,
                               baseline: StrokesBaselineLevel = .tour) -> TrendsReport {
        let rounds = input.sorted { $0.date < $1.date }
        let trends = TrendMetric.allCases.map { trend($0, rounds) }
        let strokes = StrokesGained.analyze(rounds.map(\.holes), against: baseline)
        let story = story(rounds: rounds, trends: trends, handicap: handicap.sorted { $0.date < $1.date }, before: before)
        return TrendsReport(rounds: rounds.count, trends: trends, strokes: strokes, story: story)
    }

    // MARK: Per-round values

    /// One round's value for a metric, with the chances behind it (for
    /// weighting shares), or nil when the round has no data for it.
    static func value(_ metric: TrendMetric, _ round: RoundInput) -> (value: Double, weight: Double)? {
        let holes = Double(round.scoredHoles)
        switch metric {
        case .score:
            let toPar = round.toPar ?? holeToPar(round.holes)
            guard let toPar, holes > 0 else { return nil }
            return (Double(toPar) * 18 / holes, holes)
        case .fairways:
            guard let hit = round.fairwaysHit else { return nil }
            let chances = Double(hit + (round.fairwaysMissed ?? 0))
            guard chances > 0 else { return nil }
            return (Double(hit) / chances, chances)
        case .greens:
            guard let gir = round.greensInRegulation, holes > 0 else { return nil }
            return (Double(gir) / holes, holes)
        case .putts:
            let putts = round.putts ?? holeTotal(round.holes, \.putts)
            guard let putts, putts > 0, holes > 0 else { return nil }
            return (Double(putts) * 18 / holes, holes)
        }
    }

    static func holeToPar(_ holes: [Scorecard.Hole]) -> Int? {
        let scored = holes.filter { ($0.grossScore ?? 0) > 0 && $0.par != nil }
        guard !scored.isEmpty else { return nil }
        return scored.reduce(0) { $0 + ($1.grossScore ?? 0) - ($1.par ?? 0) }
    }

    static func holeTotal(_ holes: [Scorecard.Hole], _ key: KeyPath<Scorecard.Hole, Int?>) -> Int? {
        let values = holes.compactMap { $0[keyPath: key] }
        return values.isEmpty ? nil : values.reduce(0, +)
    }

    static func weightedAverage(_ values: [(value: Double, weight: Double)]) -> Double? {
        let weight = values.map(\.weight).reduce(0, +)
        guard weight > 0 else { return nil }
        return values.map { $0.value * $0.weight }.reduce(0, +) / weight
    }

    /// Splits chronologically sorted items into an earlier and later half.
    /// With an odd count the middle item goes to neither.
    static func halves<T>(_ items: [T]) -> (early: [T], late: [T]) {
        let half = items.count / 2
        return (Array(items.prefix(half)), Array(items.suffix(half)))
    }

    static func trend(_ metric: TrendMetric, _ rounds: [RoundInput]) -> MetricTrend {
        let valued = rounds.compactMap { round in value(metric, round).map { (round, $0) } }
        var points: [TrendPoint] = []
        for (index, (round, v)) in valued.enumerated() {
            let window = valued[max(0, index - 4)...index].map { $0.1 }
            points.append(TrendPoint(roundID: round.id, date: round.date, value: v.value,
                                     rolling: weightedAverage(window) ?? v.value))
        }
        let all = valued.map { $0.1 }
        let split = halves(all)
        let enough = valued.count >= 4
        return MetricTrend(metric: metric, points: points, average: weightedAverage(all),
                           early: enough ? weightedAverage(split.early) : nil,
                           late: enough ? weightedAverage(split.late) : nil)
    }

    // MARK: Handicap story

    static func story(rounds: [RoundInput], trends: [MetricTrend], handicap: [(date: Date, value: Double)], before: Double?) -> HandicapStory {
        let start = before ?? handicap.first?.value
        let end = handicap.last?.value ?? before
        let hasHandicap = start != nil && end != nil
        let scoring = trends.first { $0.metric == .score }?.change

        // Strokes gained for each half, when both have enough tracked holes.
        let split = halves(rounds)
        let early = StrokesGained.analyze(split.early.map(\.holes))
        let late = StrokesGained.analyze(split.late.map(\.holes))
        let usesStrokes = early.holes >= minimumHolesPerHalf && late.holes >= minimumHolesPerHalf
        var components: [ComponentShift] = []
        if usesStrokes {
            for category in StrokeCategory.allCases {
                guard let a = early.categories.first(where: { $0.category == category }),
                      let b = late.categories.first(where: { $0.category == category }),
                      a.shots > 0, b.shots > 0 else { continue }
                components.append(ComponentShift(label: category.title, early: a.per18, late: b.per18))
            }
            if early.penaltyStrokes + late.penaltyStrokes > 0 {
                components.append(ComponentShift(label: "Penalties", early: early.penaltiesPer18, late: late.penaltiesPer18))
            }
        }

        let verdict: HandicapStory.Verdict
        let change: Double? = {
            if let start, let end { return end - start }
            // No handicap history: let scoring stand in.
            return scoring.map { $0 / 2 }
        }()
        if let change {
            if abs(change) < steadyHandicap { verdict = .steady }
            else { verdict = change < 0 ? .improved : .worsened }
        } else {
            verdict = .unknown
        }

        let (headline, body) = narrative(verdict: verdict, start: start, end: end,
                                         scoring: scoring, components: components, trends: trends, rounds: rounds.count)
        return HandicapStory(verdict: verdict, startHandicap: hasHandicap ? start : nil,
                             endHandicap: hasHandicap ? end : nil, scoringChange: scoring,
                             components: components, usesStrokesGained: usesStrokes,
                             trackedHoles: (early.holes, late.holes),
                             headline: headline, body: body)
    }

    static func number(_ value: Double) -> String {
        String(format: "%.1f", abs(value))
    }

    static func strokesPhrase(_ shift: ComponentShift) -> String {
        "\(shift.label.lowercased()) (\(shift.gain >= 0 ? "+" : "−")\(number(shift.gain)) per 18)"
    }

    static func statPhrase(_ trend: MetricTrend) -> String? {
        guard let change = trend.change else { return nil }
        switch trend.metric {
        case .score: return nil
        case .fairways, .greens:
            let points = Int((abs(change) * 100).rounded())
            return "\(trend.metric == .fairways ? "fairways" : "greens in regulation") \(change > 0 ? "up" : "down") \(points) points"
        case .putts:
            return "putts \(change > 0 ? "up" : "down") \(number(change)) per 18"
        }
    }

    static func list(_ items: [String]) -> String {
        switch items.count {
        case 0: return ""
        case 1: return items[0]
        case 2: return "\(items[0]) and \(items[1])"
        default: return items.dropLast().joined(separator: ", ") + ", and " + items[items.count - 1]
        }
    }

    static func narrative(verdict: HandicapStory.Verdict, start: Double?, end: Double?, scoring: Double?,
                          components: [ComponentShift], trends: [MetricTrend], rounds: Int) -> (String, String) {
        if rounds < 4 {
            return ("Not enough rounds yet", "Play at least 4 rounds in this time frame to compare the early rounds with the recent ones.")
        }

        let gains = components.filter { $0.gain >= meaningfulStrokes }.sorted { $0.gain > $1.gain }
        let losses = components.filter { $0.gain <= -meaningfulStrokes }.sorted { $0.gain < $1.gain }
        let better = trends.filter { $0.direction == .better && $0.metric != .score }
        let worse = trends.filter { $0.direction == .worse && $0.metric != .score }

        var opening = ""
        if let start, let end {
            let delta = end - start
            if abs(delta) < 0.05 {
                opening = "Your handicap held at \(number(end))."
            } else {
                opening = "Your handicap went from \(number(start)) to \(number(end)) (\(delta < 0 ? "−" : "+")\(number(delta)))."
            }
        } else if let scoring {
            opening = "With no handicap history in this window, this compares scoring instead: your recent rounds are \(number(scoring)) strokes per 18 \(scoring <= 0 ? "better" : "worse") than the early ones."
        }

        let strokesUp = list(gains.map(strokesPhrase))
        let strokesDown = list(losses.map(strokesPhrase))
        let statsUp = list(better.compactMap(statPhrase))
        let statsDown = list(worse.compactMap(statPhrase))
        let hasStrokes = !components.isEmpty

        switch verdict {
        case .improved, .worsened:
            let improved = verdict == .improved
            let drivers = improved ? (hasStrokes ? strokesUp : statsUp) : (hasStrokes ? strokesDown : statsDown)
            let against = improved ? (hasStrokes ? strokesDown : statsDown) : (hasStrokes ? strokesUp : statsUp)
            var body = opening
            if drivers.isEmpty {
                body += " No single part of the game stands out; the change is spread thin across everything."
            } else {
                body += " The biggest \(improved ? "gains" : "drops") came from \(drivers)."
            }
            if !against.isEmpty {
                body += " Working the other way: \(against)."
            }
            let subject = start != nil && end != nil ? "Handicap is" : "Scores are"
            return ("\(subject) \(improved ? "coming down" : "going up")", body)

        case .steady, .unknown:
            let moving = hasStrokes ? (!gains.isEmpty && !losses.isEmpty) : (!better.isEmpty && !worse.isEmpty)
            if moving {
                let up = hasStrokes ? strokesUp : statsUp
                let down = hasStrokes ? strokesDown : statsDown
                return ("Steady, but things are moving",
                        "\(opening) Under the surface the parts are offsetting: \(up) improved while \(down) slipped.".trimmingCharacters(in: .whitespaces))
            }
            let single = hasStrokes ? (strokesUp.isEmpty ? strokesDown : strokesUp) : (statsUp.isEmpty ? statsDown : statsUp)
            if !single.isEmpty {
                return ("Mostly steady",
                        "\(opening) The one part that moved: \(single).".trimmingCharacters(in: .whitespaces))
            }
            return ("Steady across the board",
                    "\(opening) Every part of the game is holding about level between your early and recent rounds in this window.".trimmingCharacters(in: .whitespaces))
        }
    }
}
