import Foundation

/// A set of driver shots summed up, in display units (yards, mph).
public struct DriveProfile: Sendable, Equatable {
    public let shots: Int
    public let carry: Double?
    public let total: Double?
    public let ballSpeed: Double?
    /// Standard deviation of carry side, yards.
    public let sideSpread: Double?
    /// Share of drives more than `DriverMetrics.missYards` off line.
    public let missShare: Double?
}

public struct DriveComparison: Sendable, Equatable {
    public let practice: DriveProfile?
    public let course: DriveProfile?

    /// Course minus practice, so negative means shorter on the course.
    public var carryChange: Double? { difference(\.carry) }
    public var ballSpeedChange: Double? { difference(\.ballSpeed) }
    public var spreadChange: Double? { difference(\.sideSpread) }

    private func difference(_ key: KeyPath<DriveProfile, Double?>) -> Double? {
        guard let course = course?[keyPath: key], let practice = practice?[keyPath: key] else { return nil }
        return course - practice
    }
}

/// One month of practice next to that month's golf.
public struct MonthLink: Sendable, Equatable, Identifiable {
    public let month: Date
    public let swings: Int
    public let practiceDays: Int
    public let rounds: Int
    public let holes: Int
    /// Strokes over par scaled to 18 holes, from finished rounds that month.
    public let toParPer18: Double?
    /// Handicap at the end of the month, when known.
    public let handicap: Double?
    public var id: Date { month }
}

public struct PracticeLink: Sendable, Equatable {
    public let months: [MonthLink]
    /// Pearson r between monthly swings and scoring, over months with rounds.
    /// Negative means more practice went with lower scores.
    public let scoringCorrelation: Double?
    public let scoringMonths: Int
    /// Pearson r between monthly swings and the handicap change that month.
    public let handicapCorrelation: Double?
    public let handicapMonths: Int

    /// Average scoring in busier versus quieter practice months.
    public var busyVersusQuiet: (busy: Double, quiet: Double, cutoff: Int)? {
        let scored = months.filter { $0.toParPer18 != nil }
        guard scored.count >= 4 else { return nil }
        let cutoff = Analysis.percentile(scored.map { Double($0.swings) }.sorted(), 0.5)
        let busy = scored.filter { Double($0.swings) > cutoff }.compactMap(\.toParPer18)
        let quiet = scored.filter { Double($0.swings) <= cutoff }.compactMap(\.toParPer18)
        guard !busy.isEmpty, !quiet.isEmpty else { return nil }
        return (busy.reduce(0, +) / Double(busy.count), quiet.reduce(0, +) / Double(quiet.count), Int(cutoff))
    }
}

public struct ScoredRound: Sendable, Equatable {
    public let date: Date
    public let holes: Int
    public let toPar: Int
    public init(date: Date, holes: Int, toPar: Int) {
        self.date = date
        self.holes = holes
        self.toPar = toPar
    }
}

public enum PracticeVsCourse {
    /// Fewer months than this and a correlation means nothing.
    public static let minimumMonths = 4

    /// Practice driver shots against tee shots hit with the driver on par
    /// 4s and 5s during rounds.
    public static func drive(practice: [ShotRecord], course: [Scorecard.Hole]) -> DriveComparison {
        let practiceDrives = practice.filter { DriverMetrics.isDriver($0.club) }
        let practiceProfile = profile(
            carry: practiceDrives.compactMap { $0.value(.carry) },
            total: practiceDrives.compactMap { $0.value(.total) },
            speed: practiceDrives.compactMap { $0.value(.ballSpeed) },
            side: practiceDrives.compactMap { $0.value(.carrySide) }
        )
        let teeShots = course.compactMap { hole -> Scorecard.HoleShot? in
            guard (hole.par ?? 0) >= 4,
                  let first = hole.shots?.min(by: { ($0.shotNumber ?? 0) < ($1.shotNumber ?? 0) }),
                  DriverMetrics.isDriver(first.club) else { return nil }
            return first
        }
        let yards = { (meters: Double?) in meters.map(Units.yards(fromMeters:)) }
        let courseProfile = profile(
            carry: teeShots.compactMap { yards($0.measurement?.carry) },
            total: teeShots.compactMap { yards($0.measurement?.total ?? $0.total) },
            speed: teeShots.compactMap { $0.measurement?.ballSpeed.map { $0 * Units.mphPerMetersPerSecond } },
            side: teeShots.compactMap { yards($0.measurement?.carrySide) }
        )
        return DriveComparison(practice: practiceProfile, course: courseProfile)
    }

    static func profile(carry: [Double], total: [Double], speed: [Double], side: [Double]) -> DriveProfile? {
        let carry = carry.filter { $0 > 0 }
        let shots = max(carry.count, speed.count)
        guard shots > 0 else { return nil }
        let median = { (values: [Double]) -> Double? in values.isEmpty ? nil : Analysis.percentile(values.sorted(), 0.5) }
        return DriveProfile(
            shots: shots,
            carry: median(carry),
            total: median(total.filter { $0 > 0 }),
            ballSpeed: speed.isEmpty ? nil : speed.reduce(0, +) / Double(speed.count),
            sideSpread: BagMetrics.standardDeviation(side),
            missShare: side.isEmpty ? nil : Double(side.filter { abs($0) > DriverMetrics.missYards }.count) / Double(side.count)
        )
    }

    /// Lines up monthly practice with that month's scoring and handicap.
    public static func link(swings: [MonthSwings], rounds: [ScoredRound], handicaps: [(date: Date, value: Double)],
                            calendar: Calendar = .current) -> PracticeLink {
        let byMonth = Dictionary(grouping: rounds.filter { $0.holes > 0 }) { calendar.dateInterval(of: .month, for: $0.date)?.start ?? $0.date }
        let history = handicaps.sorted { $0.date < $1.date }
        func handicap(before date: Date) -> Double? { history.last { $0.date < date }?.value }

        let months = swings.map { month -> MonthLink in
            let played = byMonth[month.month] ?? []
            let holes = played.map(\.holes).reduce(0, +)
            let toPar = played.map(\.toPar).reduce(0, +)
            let end = calendar.date(byAdding: .month, value: 1, to: month.month) ?? month.month
            return MonthLink(month: month.month, swings: month.swings, practiceDays: month.practiceDays,
                             rounds: played.count, holes: holes,
                             toParPer18: holes > 0 ? Double(toPar) / Double(holes) * 18 : nil,
                             handicap: handicap(before: end))
        }

        let scored = months.filter { $0.toParPer18 != nil }
        let scoring = scored.count >= minimumMonths
            ? pearson(scored.map { Double($0.swings) }, scored.compactMap(\.toParPer18)) : nil

        var swingsForHcp: [Double] = []
        var hcpChanges: [Double] = []
        for month in months {
            guard let after = month.handicap, let before = handicap(before: month.month) else { continue }
            swingsForHcp.append(Double(month.swings))
            hcpChanges.append(after - before)
        }
        let hcp = swingsForHcp.count >= minimumMonths ? pearson(swingsForHcp, hcpChanges) : nil

        return PracticeLink(months: months, scoringCorrelation: scoring, scoringMonths: scored.count,
                            handicapCorrelation: hcp, handicapMonths: swingsForHcp.count)
    }

    /// Pearson correlation, or nil when either side doesn't vary.
    public static func pearson(_ xs: [Double], _ ys: [Double]) -> Double? {
        guard xs.count == ys.count, xs.count > 1 else { return nil }
        let n = Double(xs.count)
        let mx = xs.reduce(0, +) / n, my = ys.reduce(0, +) / n
        var sxy = 0.0, sxx = 0.0, syy = 0.0
        for (x, y) in zip(xs, ys) {
            sxy += (x - mx) * (y - my)
            sxx += (x - mx) * (x - mx)
            syy += (y - my) * (y - my)
        }
        guard sxx > 0, syy > 0 else { return nil }
        return sxy / (sxx * syy).squareRoot()
    }

    /// Plain words for a correlation coefficient.
    public static func strength(_ r: Double) -> String {
        switch abs(r) {
        case ..<0.2: return "no real link"
        case ..<0.4: return "a weak link"
        case ..<0.6: return "a moderate link"
        default: return "a strong link"
        }
    }
}
