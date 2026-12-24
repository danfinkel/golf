import Foundation

/// The Feed's minimum age, worked out from a birth month and year.
public enum FeedAge {
    public static let minimum = 13

    /// The day someone born in this month is old enough for sure: the first
    /// of the month after the birthday, since the day itself isn't asked.
    /// Nil when it can't be a birthday: month 13, next year, 1850.
    public static func allowedFrom(month: Int, year: Int, now: Date = .now,
                                   calendar: Calendar = Calendar(identifier: .gregorian)) -> Date? {
        let today = calendar.dateComponents([.year, .month], from: now)
        guard let thisYear = today.year, let thisMonth = today.month,
              (1...12).contains(month), (thisYear - 120...thisYear).contains(year),
              year < thisYear || month <= thisMonth else { return nil }
        let next = month == 12 ? (year: year + 1, month: 1) : (year: year, month: month + 1)
        return calendar.date(from: DateComponents(year: next.year + minimum, month: next.month, day: 1))
    }
}
