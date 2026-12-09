import Foundation

/// Which rounds an analysis covers: the latest few, or a time frame back
/// from today.
public enum RoundWindow: String, CaseIterable, Identifiable, Sendable {
    case last5 = "Last 5"
    case month = "1M"
    case threeMonths = "3M"
    case sixMonths = "6M"
    case year = "1Y"
    case all = "All"

    public var id: String { rawValue }

    /// The earliest date in the window, or nil when it isn't a time frame.
    public func start(now: Date = Date(), calendar: Calendar = .current) -> Date? {
        switch self {
        case .month: return calendar.date(byAdding: .month, value: -1, to: now)
        case .threeMonths: return calendar.date(byAdding: .month, value: -3, to: now)
        case .sixMonths: return calendar.date(byAdding: .month, value: -6, to: now)
        case .year: return calendar.date(byAdding: .year, value: -1, to: now)
        case .last5, .all: return nil
        }
    }

    /// The rounds in the window, newest first, from rounds in any order.
    public func select<Round>(_ rounds: [Round], date: (Round) -> Date,
                              now: Date = Date(), calendar: Calendar = .current) -> [Round] {
        let newestFirst = rounds.sorted { date($0) > date($1) }
        switch self {
        case .last5: return Array(newestFirst.prefix(5))
        case .all: return newestFirst
        default:
            guard let start = start(now: now, calendar: calendar) else { return newestFirst }
            return newestFirst.filter { date($0) >= start }
        }
    }

    /// How the window reads in a sentence, e.g. "in the last 3 months".
    public var phrase: String {
        switch self {
        case .last5: return "in your last 5 rounds"
        case .month: return "in the last month"
        case .threeMonths: return "in the last 3 months"
        case .sixMonths: return "in the last 6 months"
        case .year: return "in the last year"
        case .all: return "across all rounds"
        }
    }
}
