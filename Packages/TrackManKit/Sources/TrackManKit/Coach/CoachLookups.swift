import Foundation

/// What "Ask the coach" can look up for itself, so a question can reach past
/// the round or session on screen. Each lookup takes the plain words and
/// numbers a language model sends and returns a short text. Code computes
/// every number, and nothing here changes any data.
///
/// A name or date that doesn't match comes back as a sentence saying what
/// would, so the model can try again.
public struct CoachLookups: Sendable {
    /// Rounds listed one by one in an answer; averages cover all that match.
    public static let maxListed = 10

    /// Finished rounds, newest first.
    public let rounds: [RoundFacts]
    /// Practice shots, not the shots hit in rounds.
    public let practice: [ShotRecord]

    public init(rounds: [RoundFacts] = [], practice: [ShotRecord] = []) {
        self.rounds = rounds.sorted { $0.date > $1.date }
        self.practice = practice
    }

    /// The day as the lookups take and give it, "2026-11-20", in the phone's
    /// time zone.
    public static func isoDay(_ date: Date) -> String { String(CoachContext.day(date).suffix(10)) }

    // MARK: - Rounds

    /// Rounds at a course (part of its name, or "" for any) between two days
    /// ("" for no limit), newest first, with their averages. `count` limits
    /// how many are used; 0 means all.
    public func findRounds(course: String, from: String, to: String, count: Int) -> String {
        if let problem = Self.dateProblem(from, to) { return problem }
        let found = limit(matching(course: course).filter { Self.isDay(Self.isoDay($0.date), from: from, to: to) }, to: count)
        guard !found.isEmpty else { return noRounds(course: course) }

        var lines = ["\(found.count) round\(found.count == 1 ? "" : "s"), newest first:"]
        lines += found.prefix(Self.maxListed).map(Self.line)
        if found.count > Self.maxListed { lines.append("(\(found.count - Self.maxListed) older ones not listed)") }
        if found.count > 1 {
            let averages = CoachContext.RoundAverages(found)
            var scores: [String] = []
            if let value = averages.average18 { scores.append("18-hole score \(CoachContext.one(value)) over \(averages.count18)") }
            if let value = averages.average9 { scores.append("9-hole score \(CoachContext.one(value)) over \(averages.count9)") }
            lines.append("Averages of all \(found.count): " + (scores + CoachContext.roundStats(averages)).joined(separator: "; "))
        }
        return lines.joined(separator: "\n")
    }

    /// The hole-by-hole scores and strokes gained of the rounds on one day.
    public func holes(date: String, course: String) -> String {
        let day = Self.trimmed(date)
        guard Self.isValidDay(day) else { return Self.dateHelp }
        let found = matching(course: course).filter { Self.isoDay($0.date) == day }
        guard !found.isEmpty else {
            let days = matching(course: course).prefix(Self.maxListed).map { Self.isoDay($0.date) }
            return days.isEmpty ? noRounds(course: course)
                : "No round on \(day). Rounds were on: \(days.joined(separator: ", "))."
        }
        return found.prefix(2).map { CoachContext.roundLines($0).joined(separator: "\n") }.joined(separator: "\n\n")
    }

    // MARK: - Strokes gained

    /// Where strokes go over the last `count` rounds (0 for all). `part` is a
    /// `StrokeCategory` id for its distances, or "all" for each part's total
    /// and the distances that cost the most.
    public func strokesGained(part: String, course: String, count: Int) -> String {
        let key = Self.key(part)
        let picked = StrokeCategory.allCases.first { Self.key($0.rawValue) == key || Self.key($0.title) == key }
        guard picked != nil || key.isEmpty || key == "all" else {
            return "Unknown part \"\(part)\". Use one of: \((["all"] + StrokeCategory.allCases.map(\.rawValue)).joined(separator: ", "))."
        }
        let found = limit(matching(course: course), to: count)
        guard !found.isEmpty else { return noRounds(course: course) }
        let report = StrokesGained.analyze(found.map(\.holes))
        guard report.holes > 0 else { return "None of these \(found.count) rounds have tracked shots, so strokes gained can't be worked out." }

        var lines = ["Last \(found.count) round\(found.count == 1 ? "" : "s"), \(Self.isoDay(found.last!.date)) to \(Self.isoDay(found.first!.date))."]
        guard let category = picked else {
            lines += CoachContext.strokesLines(report, detail: false)
            let worst = report.distances.filter { $0.per18 < 0 }.sorted { $0.per18 < $1.per18 }.prefix(4)
            if !worst.isEmpty {
                lines.append("Distances that cost the most:")
                lines += worst.map { "\($0.category.title), \(Self.line($0))" }
            }
            return lines.joined(separator: "\n")
        }
        let distances = report.distances(category)
        guard !distances.isEmpty else { return "No \(category.title.lowercased()) shots tracked in these rounds." }
        let total = distances.reduce(0) { $0 + $1.per18 }
        lines.append("\(category.title), strokes gained vs an approximate tour baseline: \(CoachContext.signed(total)) per 18 holes. By starting distance:")
        lines += distances.map(Self.line)
        return lines.joined(separator: "\n")
    }

    // MARK: - Practice

    /// Practice numbers for a club ("all" for every club) between two days.
    /// With a metric, its average, spread and change by session; with "all",
    /// the main metrics, or each club's carry when every club is asked for.
    public func practice(club: String, metric: String, from: String, to: String) -> String {
        if let problem = Self.dateProblem(from, to) { return problem }
        let kit = ShotToolkit(shots: practice.filter { Self.isDay(Self.isoDay($0.date), from: from, to: to) })
        guard !kit.shots.isEmpty else {
            guard let last = practice.map(\.date).max() else { return "No practice shots saved." }
            return "No practice shots in those dates. The last were on \(Self.isoDay(last))."
        }
        guard let picked = kit.club(named: club) else {
            return "No practice shots with \"\(club)\" in those dates. Clubs hit: \(kit.clubs.map(\.club).joined(separator: ", "))."
        }
        let metricKey = Self.key(metric)
        guard metricKey.isEmpty || metricKey == "all" else {
            guard ShotToolkit.metric(named: metric) != nil else { return ToolkitError.unknownMetric(metric).message }
            let name = picked ?? "all"
            return kit.describe(metric: metric, club: name) + "\n" + kit.trend(metric: metric, club: name)
        }

        let shots = kit.shots(club: picked)
        let days = shots.map(\.date)
        let sessions = Set(shots.map(\.sessionID)).count
        let span = "\(shots.count) practice shots in \(sessions) session\(sessions == 1 ? "" : "s"), \(Self.isoDay(days.min()!)) to \(Self.isoDay(days.max()!))"
        guard let clubID = picked else {
            let clubs = kit.clubs.map { club -> (carry: Double, text: String) in
                let carry = CoachContext.stats(kit.shots(club: club.club), .carry)
                let text = carry.map { "carry \(CoachContext.describe($0, .carry))" } ?? "carry not measured"
                return (carry?.mean ?? -1, "\(ClubMetrics.label(club.club)): \(text) (\(club.shots) shots)")
            }
            return (["\(span). Average ± spread:"] + clubs.sorted { $0.carry > $1.carry }.map { $0.text }).joined(separator: "\n")
        }
        var lines = ["\(ClubMetrics.label(clubID)), \(span). Average ± spread:"]
        for metric in CoachContext.practiceMetrics {
            if let stats = CoachContext.stats(shots, metric) { lines.append("\(metric.label): \(CoachContext.describe(stats, metric))") }
        }
        if let strike = CoachContext.strikeLine(shots) { lines.append(strike) }
        return lines.joined(separator: "\n")
    }

    // MARK: - Matching

    static let dateHelp = "Dates must look like 2026-11-20, or be empty for no limit."

    /// Rounds whose course name contains `course`, ignoring case and accents.
    private func matching(course: String) -> [RoundFacts] {
        let name = Self.trimmed(course)
        guard !name.isEmpty, name.lowercased() != "all" else { return rounds }
        return rounds.filter { $0.courseName?.range(of: name, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    private func limit(_ rounds: [RoundFacts], to count: Int) -> [RoundFacts] {
        count > 0 ? Array(rounds.prefix(count)) : rounds
    }

    private func noRounds(course: String) -> String {
        guard !rounds.isEmpty else { return "No finished rounds saved." }
        let names = Set(rounds.compactMap { $0.courseName?.trimmingCharacters(in: .whitespaces) }).sorted()
        let span = "Saved rounds run from \(Self.isoDay(rounds.last!.date)) to \(Self.isoDay(rounds.first!.date))"
        return "No rounds match. \(span), at: \(names.prefix(20).joined(separator: ", "))."
    }

    private static func line(_ round: RoundFacts) -> String {
        var parts = [isoDay(round.date)]
        if let course = round.courseName?.trimmingCharacters(in: .whitespaces), !course.isEmpty { parts.append(course) }
        if let holes = round.holesPlayed { parts.append("\(holes) holes") }
        if let gross = round.grossScore {
            parts.append("score \(gross)" + (round.toPar.map { " (\(RoundMetrics.toParLabel($0)))" } ?? ""))
        }
        if let putts = round.putts { parts.append("\(putts) putts") }
        if let greens = round.greensInRegulation { parts.append("\(greens) greens") }
        if let hit = round.fairwaysHit {
            parts.append("fairways \(hit) of \(hit + (round.fairwaysLeft ?? 0) + (round.fairwaysRight ?? 0))")
        }
        return parts.joined(separator: ", ")
    }

    private static func line(_ gain: DistanceGain) -> String {
        "\(gain.label): \(CoachContext.signed(gain.per18)) per 18 holes (\(gain.shots) shots, \(CoachContext.two(gain.perShot)) a shot)"
    }

    private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private static func key(_ text: String) -> String { text.lowercased().filter { !$0.isWhitespace } }

    static func isValidDay(_ text: String) -> Bool {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.map(\.count) == [4, 2, 2] else { return false }
        let numbers = parts.compactMap { Int($0) }
        return numbers.count == 3 && (1...12).contains(numbers[1]) && (1...31).contains(numbers[2])
    }

    private static func dateProblem(_ from: String, _ to: String) -> String? {
        [from, to].map(trimmed).allSatisfy { $0.isEmpty || isValidDay($0) } ? nil : dateHelp
    }

    /// Days written year first sort as text, so no time zone comes into it.
    private static func isDay(_ day: String, from: String, to: String) -> Bool {
        let from = trimmed(from), to = trimmed(to)
        return (from.isEmpty || day >= from) && (to.isEmpty || day <= to)
    }
}
