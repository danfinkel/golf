import Foundation

/// The text summary the "Ask the coach" feature sends to Claude: one round
/// or practice session, plus the player's recent baseline so answers can
/// compare to their own norm. Distances are in yards and speeds in mph, as
/// the app shows them. Shot positions and TrackMan ids are left out.
public enum CoachContext {
    /// How many earlier rounds make the round baseline.
    public static let baselineRounds = 10
    /// How far back practice shots count toward the session baseline.
    public static let baselineDays = 90

    // MARK: - Rounds

    /// The round's own numbers, then the same numbers averaged over
    /// `baseline` (the player's other recent finished rounds). `compact`
    /// leaves out the hole-by-hole scores and the strokes-gained detail, for
    /// the on-device model's small context window.
    public static func round(_ round: RoundFacts, baseline: [RoundFacts], compact: Bool = false) -> String {
        var lines = roundLines(round, heading: "THIS ROUND", compact: compact)

        lines.append("")
        let others = baseline.filter { $0.id != round.id }
        if others.isEmpty {
            lines.append("BASELINE: no other rounds yet.")
        } else {
            let dates = others.map(\.date)
            lines.append("BASELINE: the player's \(others.count) other recent rounds (\(day(dates.min()!)) to \(day(dates.max()!))), averaged.")
            let averages = RoundAverages(others)
            if let avg18 = averages.average18 { lines.append("18-hole score average \(one(avg18)) over \(averages.count18) rounds.") }
            if let avg9 = averages.average9 { lines.append("9-hole score average \(one(avg9)) over \(averages.count9) rounds.") }
            lines.append(contentsOf: roundStats(averages))
            lines.append(contentsOf: strokesLines(StrokesGained.analyze(others.map(\.holes)), detail: !compact))
        }
        return lines.joined(separator: "\n")
    }

    /// One round's own numbers.
    static func roundLines(_ round: RoundFacts, heading: String = "ROUND", compact: Bool = false) -> [String] {
        var lines: [String] = []
        let title = [round.courseName?.trimmingCharacters(in: .whitespaces), round.teeName.map { "\($0) tees" },
                     day(round.date), round.holesPlayed.map { "\($0) holes" }]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        lines.append("\(heading): \(title)")

        var score: [String] = []
        if let gross = round.grossScore {
            score.append("Score \(gross)" + (round.toPar.map { " (\(RoundMetrics.toParLabel($0)) to par)" } ?? ""))
        }
        if let out = round.outScore, let inn = round.inScore { score.append("out \(out), in \(inn)") }
        if let hcp = round.courseHandicap {
            score.append("course handicap \(one(hcp))" + (round.netScore.map { ", net \($0)" } ?? ""))
        }
        if !score.isEmpty { lines.append(score.joined(separator: "; ") + ".") }
        lines.append(contentsOf: roundStats(RoundAverages([round])))

        if let mix = scoringMix(round) { lines.append("Scoring: \(mix).") }
        lines.append(contentsOf: strokesLines(StrokesGained.analyze([round.holes]), detail: !compact))

        let holes = round.holes.sorted { ($0.holeNumber ?? 0) < ($1.holeNumber ?? 0) }.compactMap { hole -> String? in
            guard let number = hole.holeNumber, let gross = hole.grossScore else { return nil }
            var text = "\(number): par \(hole.par.map(String.init) ?? "?") score \(gross)"
            if let putts = hole.putts { text += " putts \(putts)" }
            if let distance = hole.distance, distance > 0 { text += " \(whole(Units.yards(fromMeters: distance))) yd" }
            return text
        }
        if !holes.isEmpty, !compact { lines.append("Holes: " + holes.joined(separator: "; ") + ".") }
        return lines
    }

    /// Per-hole rates over a set of rounds, so 9- and 18-hole rounds mix.
    struct RoundAverages {
        var holes = 0
        var toParPer18: Double?
        var puttsPerHole: Double?
        var fairwayShare: Double?
        var missLeft = 0, missRight = 0, fairwaysHit = 0
        var girShare: Double?
        var driveAverageYards: Double?
        var longestDriveYards: Double?
        var average18: Double?, count18 = 0
        var average9: Double?, count9 = 0

        init(_ rounds: [RoundFacts]) {
            var toPar = 0, toParHoles = 0, putts = 0, puttHoles = 0, gir = 0, girHoles = 0
            var drives: [Double] = []
            for round in rounds {
                let holesPlayed = round.holesPlayed ?? round.holes.count
                holes += holesPlayed
                if let value = round.toPar, holesPlayed > 0 { toPar += value; toParHoles += holesPlayed }
                if let value = round.putts, holesPlayed > 0 { putts += value; puttHoles += holesPlayed }
                if let value = round.greensInRegulation, holesPlayed > 0 { gir += value; girHoles += holesPlayed }
                if let hit = round.fairwaysHit {
                    fairwaysHit += hit
                    missLeft += round.fairwaysLeft ?? 0
                    missRight += round.fairwaysRight ?? 0
                }
                if let drive = round.driveAverageMeters { drives.append(Units.yards(fromMeters: drive)) }
                if let longest = round.driveMaxMeters.map(Units.yards(fromMeters:)) {
                    longestDriveYards = max(longestDriveYards ?? 0, longest)
                }
            }
            if toParHoles > 0 { toParPer18 = Double(toPar) / Double(toParHoles) * 18 }
            if puttHoles > 0 { puttsPerHole = Double(putts) / Double(puttHoles) }
            if girHoles > 0 { girShare = Double(gir) / Double(girHoles) }
            let fairways = fairwaysHit + missLeft + missRight
            if fairways > 0 { fairwayShare = Double(fairwaysHit) / Double(fairways) }
            if !drives.isEmpty { driveAverageYards = drives.reduce(0, +) / Double(drives.count) }
            let scores18 = rounds.filter { $0.holesPlayed == 18 }.compactMap(\.grossScore)
            let scores9 = rounds.filter { $0.holesPlayed == 9 }.compactMap(\.grossScore)
            count18 = scores18.count
            count9 = scores9.count
            if !scores18.isEmpty { average18 = Double(scores18.reduce(0, +)) / Double(scores18.count) }
            if !scores9.isEmpty { average9 = Double(scores9.reduce(0, +)) / Double(scores9.count) }
        }
    }

    static func roundStats(_ a: RoundAverages) -> [String] {
        var parts: [String] = []
        if let value = a.toParPer18 { parts.append("to par per 18 holes \(signed(value))") }
        if let value = a.puttsPerHole { parts.append("putts per hole \(two(value))") }
        if let value = a.fairwayShare {
            parts.append("fairways hit \(percent(value)) (\(a.fairwaysHit) hit, \(a.missLeft) missed left, \(a.missRight) missed right)")
        }
        if let value = a.girShare { parts.append("greens in regulation \(percent(value))") }
        if let value = a.driveAverageYards { parts.append("drive average \(whole(value)) yd") }
        if let value = a.longestDriveYards { parts.append("longest drive \(whole(value)) yd") }
        return parts.isEmpty ? [] : [parts.joined(separator: "; ") + "."]
    }

    static func scoringMix(_ round: RoundFacts) -> String? {
        let pairs: [(String, Int?)] = [("eagles", round.eagles), ("birdies", round.birdies), ("pars", round.pars),
                                       ("bogeys", round.bogeys), ("doubles", round.doubleBogeys),
                                       ("triples or worse", round.triplesOrWorse)]
        let parts = pairs.compactMap { name, value in value.map { "\($0) \(name)" } }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    static func strokesLines(_ report: StrokesReport, detail showDetail: Bool = true) -> [String] {
        guard report.holes > 0 else { return [] }
        var lines: [String] = []
        let categories = report.categories.filter { $0.shots > 0 }
            .map { "\($0.category.title.lowercased()) \(signed($0.per18))" }
        lines.append("Strokes gained per 18 holes vs an approximate tour baseline, from \(report.holes) tracked holes: "
                     + (categories + ["penalties \(signed(report.penaltiesPer18))", "total \(signed(report.totalPer18))"])
                        .joined(separator: ", ") + ".")
        let handicaps = report.handicaps.categories.map { "\($0.category.title.lowercased()) \(handicapText($0.handicap))" }
        if !handicaps.isEmpty {
            lines.append("Each part of the game as the handicap of a golfer who'd typically play it that way (approximate; + is a plus handicap): "
                         + handicaps.joined(separator: ", ") + (report.handicaps.total.map { "; overall \(handicapText($0))" } ?? "") + ".")
        }
        guard showDetail else { return lines }
        var detail: [String] = []
        if let share = report.scrambleShare { detail.append("scrambling \(percent(share)) (\(report.scrambles) of \(report.scrambleChances))") }
        if let share = report.threePuttShare { detail.append("three-putts \(percent(share)) of holes") }
        if report.penaltyStrokes > 0 { detail.append("\(report.penaltyStrokes) penalty strokes") }
        let proximity = report.proximity.filter { $0.shots > 0 }
            .map { "\($0.label) \(whole($0.medianFeet)) ft median (\($0.shots) shots)" }
        if !proximity.isEmpty { detail.append("approach proximity " + proximity.joined(separator: ", ")) }
        let putting = report.putting.filter { $0.holes > 0 }
            .map { "\($0.label) \(two($0.averagePutts)) putts avg" }
        if !putting.isEmpty { detail.append("first putt " + putting.joined(separator: ", ")) }
        if !detail.isEmpty { lines.append(detail.joined(separator: "; ") + ".") }
        return lines
    }

    // MARK: - Practice sessions

    /// The metrics summarised for each club, in this order.
    static let practiceMetrics: [ShotMetric] = [
        .carry, .total, .ballSpeed, .clubSpeed, .smashFactor, .launchAngle, .spinRate,
        .attackAngle, .clubPath, .faceAngle, .faceToPath, .carrySide, .maxHeight,
    ]

    /// Fewer metrics, for the on-device model's small context window.
    static let compactPracticeMetrics: [ShotMetric] = [
        .carry, .ballSpeed, .clubSpeed, .smashFactor, .launchAngle, .spinRate, .clubPath, .faceToPath, .carrySide,
    ]
    /// Clubs kept in a compact summary, most-hit first.
    public static let compactClubs = 4

    /// The session's numbers per club (average and spread), each next to the
    /// same club's numbers from `baseline` (the player's other recent
    /// practice shots). `compact` keeps the most-hit clubs and fewer metrics.
    public static func practice(kind: String?, date: Date, shots: [ShotRecord], baseline: [ShotRecord],
                                compact: Bool = false) -> String {
        var lines: [String] = []
        let sessionIDs = Set(shots.map(\.sessionID))
        let others = baseline.filter { !sessionIDs.contains($0.sessionID) }
        let kindText = kind.map { Metrics.kindLabel($0) } ?? "Practice"
        lines.append("THIS SESSION: \(kindText), \(day(date)), \(shots.count) shots.")
        let otherSessions = Set(others.map(\.sessionID)).count
        if others.isEmpty {
            lines.append("BASELINE: no other practice shots in the last \(baselineDays) days.")
        } else {
            lines.append("BASELINE: the same club's shots from the player's \(otherSessions) other sessions in the last \(baselineDays) days (\(others.count) shots).")
        }
        lines.append("Each metric: this session's average ± standard deviation, then [baseline average ± sd].")
        lines.append("")

        let byClub = Dictionary(grouping: shots, by: \.club)
        let baselineByClub = Dictionary(grouping: others, by: \.club)
        let clubs = byClub.keys.sorted { (byClub[$0]!.count, $1) > (byClub[$1]!.count, $0) }
        let shown = compact ? Array(clubs.prefix(compactClubs)) : clubs
        if shown.count < clubs.count {
            lines.append("Showing the \(shown.count) most-hit of \(clubs.count) clubs.")
        }
        for club in shown {
            let clubShots = byClub[club]!
            let base = baselineByClub[club] ?? []
            lines.append("\(ClubMetrics.label(club)): \(clubShots.count) shots"
                         + (base.isEmpty ? ", no baseline" : " [baseline \(base.count) shots]"))
            for metric in compact ? compactPracticeMetrics : practiceMetrics {
                guard let mine = stats(clubShots, metric) else { continue }
                var text = "  \(metric.label): \(describe(mine, metric))"
                if let theirs = stats(base, metric) { text += " [\(describe(theirs, metric))]" }
                lines.append(text)
            }
            if let strike = strikeLine(clubShots) { lines.append("  \(strike)") }
        }
        return lines.joined(separator: "\n")
    }

    struct Stats: Equatable {
        let mean: Double
        let sd: Double
        let count: Int
    }

    /// Average and population spread of one metric, in display units.
    static func stats(_ shots: [ShotRecord], _ metric: ShotMetric) -> Stats? {
        let values = shots.compactMap { $0.value(metric) }  // already in display units
        guard !values.isEmpty else { return nil }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(values.count)
        return Stats(mean: mean, sd: variance.squareRoot(), count: values.count)
    }

    static func describe(_ stats: Stats, _ metric: ShotMetric) -> String {
        let digits = metric.precision
        let unit = metric.unit.isEmpty ? "" : (metric.unit == "°" ? "°" : " \(metric.unit)")
        var text = fixed(stats.mean, digits) + unit
        if stats.count > 1 { text += " ± " + fixed(stats.sd, digits) }
        if metric == .carrySide { text += stats.mean >= 0 ? " (right)" : " (left)" }
        return text
    }

    /// Where on the face the ball was struck, when measured.
    static func strikeLine(_ shots: [ShotRecord]) -> String? {
        guard let offset = stats(shots, .impactOffset), let height = stats(shots, .impactHeight) else { return nil }
        let toe = offset.mean >= 0 ? "toward the toe" : "toward the heel"
        let high = height.mean >= 0 ? "high" : "low"
        return "Strike: average \(fixed(abs(offset.mean), 0)) mm \(toe), \(fixed(abs(height.mean), 0)) mm \(high) on the face (\(offset.count) shots)."
    }

    // MARK: - Suggested questions

    public static func suggestedQuestions(forRound _: RoundFacts) -> [String] {
        ["How did this round compare to my usual?",
         "Where did I lose the most strokes?",
         "What should I practice before my next round?"]
    }

    public static func suggestedQuestions(forPracticeClubs clubs: [String]) -> [String] {
        var questions = ["How did this session compare to my usual?", "What's the one thing to work on next session?"]
        if let club = clubs.first { questions.insert("How consistent was my \(ClubMetrics.label(club))?", at: 1) }
        return questions
    }

    // MARK: - Formatting (locale independent, so the text is the same on every phone)

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "EEE yyyy-MM-dd"
        return formatter
    }()

    static func day(_ date: Date) -> String { dayFormatter.string(from: date) }
    static func fixed(_ value: Double, _ digits: Int) -> String { String(format: "%.\(digits)f", value) }
    static func whole(_ value: Double) -> String { fixed(value, 0) }
    static func one(_ value: Double) -> String { fixed(value, 1) }
    /// A handicap, with plus handicaps written "+1.2".
    static func handicapText(_ value: Double) -> String { value < 0 ? "+" + one(-value) : one(value) }
    static func two(_ value: Double) -> String { fixed(value, 2) }
    static func percent(_ share: Double) -> String { fixed(share * 100, 0) + "%" }
    static func signed(_ value: Double) -> String {
        let text = fixed(value, 1)
        return value > 0.049 ? "+" + text : (text == "-0.0" ? "0.0" : text)
    }
}
