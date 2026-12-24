import Foundation

/// What happened on one calendar day, for the month calendar.
public struct DayLog: Sendable, Equatable, Identifiable {
    public let day: Date
    public let swings: Int
    public let sessions: Int
    public let rounds: Int
    public var id: Date { day }
    public var isActive: Bool { sessions > 0 || rounds > 0 }
}

public enum HomeMetrics {
    /// Full swings across all sessions (putting excluded).
    public static func totalSwings(_ activities: [ActivitySample], from start: Date? = nil, to end: Date? = nil) -> Int {
        activities.reduce(0) { sum, activity in
            guard Metrics.isFullSwing(typename: activity.typename, kind: activity.kind),
                  let strokes = activity.strokeCount, strokes > 0 else { return sum }
            if let start, activity.date < start { return sum }
            if let end, activity.date >= end { return sum }
            return sum + strokes
        }
    }

    /// The local month containing `date`, as [start, end).
    public static func month(containing date: Date, calendar: Calendar = .current) -> DateInterval? {
        calendar.dateInterval(of: .month, for: date)
    }

    /// One entry per day of the month containing `date`, first day first.
    /// A session is any activity with shots; rounds are course scorecards.
    public static func monthLog(
        containing date: Date,
        activities: [ActivitySample],
        roundDates: [Date],
        calendar: Calendar = .current
    ) -> [DayLog] {
        guard let month = month(containing: date, calendar: calendar) else { return [] }
        var swings: [Date: Int] = [:]
        var sessions: [Date: Int] = [:]
        var rounds: [Date: Int] = [:]
        for activity in activities where month.contains(activity.date) && activity.date < month.end {
            guard let strokes = activity.strokeCount, strokes > 0 else { continue }
            let day = calendar.startOfDay(for: activity.date)
            sessions[day, default: 0] += 1
            if Metrics.isFullSwing(typename: activity.typename, kind: activity.kind) {
                swings[day, default: 0] += strokes
            }
        }
        for roundDate in roundDates where month.contains(roundDate) && roundDate < month.end {
            rounds[calendar.startOfDay(for: roundDate), default: 0] += 1
        }
        var result: [DayLog] = []
        var day = month.start
        while day < month.end {
            result.append(DayLog(day: day, swings: swings[day] ?? 0, sessions: sessions[day] ?? 0, rounds: rounds[day] ?? 0))
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return result
    }

    /// Consecutive days with any TrackMan activity, ending today or yesterday.
    public static func streak(activeDays: Set<Date>, today: Date, calendar: Calendar = .current) -> Int {
        var day = calendar.startOfDay(for: today)
        if !activeDays.contains(day) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day), activeDays.contains(yesterday) else { return 0 }
            day = yesterday
        }
        var count = 0
        while activeDays.contains(day) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }
}

public struct MonthSwings: Sendable, Equatable, Identifiable {
    public let month: Date
    public let swings: Int
    public let practiceDays: Int
    public var id: Date { month }
}

extension HomeMetrics {
    /// Full swings and practice days per local month for the `months`
    /// months ending with `now`'s month, oldest first, zero months included.
    /// `rounds` add their swings, but a round isn't a practice day.
    public static func monthlySwings(_ activities: [ActivitySample], rounds: [ActivitySample] = [], endingAt now: Date, months: Int = 12, calendar: Calendar = .current) -> [MonthSwings] {
        guard months > 0, let current = calendar.dateInterval(of: .month, for: now)?.start,
              let first = calendar.date(byAdding: .month, value: -(months - 1), to: current) else { return [] }
        var swings: [Date: Int] = [:]
        var days: [Date: Set<Date>] = [:]
        for activity in activities where activity.date >= first {
            guard Metrics.isFullSwing(typename: activity.typename, kind: activity.kind),
                  let strokes = activity.strokeCount, strokes > 0,
                  let month = calendar.dateInterval(of: .month, for: activity.date)?.start else { continue }
            swings[month, default: 0] += strokes
            days[month, default: []].insert(calendar.startOfDay(for: activity.date))
        }
        for round in rounds where round.date >= first {
            guard let strokes = round.strokeCount, strokes > 0,
                  let month = calendar.dateInterval(of: .month, for: round.date)?.start else { continue }
            swings[month, default: 0] += strokes
        }
        return (0..<months).compactMap { offset in
            guard let month = calendar.date(byAdding: .month, value: offset, to: first) else { return nil }
            return MonthSwings(month: month, swings: swings[month] ?? 0, practiceDays: days[month]?.count ?? 0)
        }
    }

    /// The longest run of consecutive active days ever.
    public static func longestStreak(activeDays: Set<Date>, calendar: Calendar = .current) -> Int {
        var best = 0
        for day in activeDays {
            // Count only from the first day of each run.
            if let previous = calendar.date(byAdding: .day, value: -1, to: day), activeDays.contains(previous) { continue }
            var length = 0
            var cursor = day
            while activeDays.contains(cursor) {
                length += 1
                guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
                cursor = next
            }
            best = max(best, length)
        }
        return best
    }
}
