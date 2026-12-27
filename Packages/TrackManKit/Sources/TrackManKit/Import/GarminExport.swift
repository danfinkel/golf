import Foundation

/// The app a file was recognized as coming from.
public enum ImportSource: Sendable, Equatable {
    /// Practice sessions from Garmin Golf, recorded with an Approach R10.
    case garminGolf

    public var name: String {
        switch self {
        case .garminGolf: return "Garmin Golf"
        }
    }
}

/// What's particular about Garmin Golf's practice CSVs. Garmin doesn't
/// document the format; `docs/csv-import.md` says what this is based on.
enum GarminExport {
    static func matches(_ columns: [CSVColumn]) -> Bool {
        let keys = Set(columns.map(\.key))
        return keys.contains("club type")
            && !keys.isDisjoint(with: ["carry deviation distance", "carry deviation angle", "spin rate type"])
    }

    /// Garmin writes a comma in a club's name without quoting it, which
    /// pushes the rest of the row over. Puts the name back together when
    /// that makes the club speed column a number again.
    static func rejoinClubName(_ row: [String], columns: [CSVColumn]) -> [String] {
        let extra = row.count - columns.count
        guard extra > 0, matches(columns),
              let name = columns.firstIndex(where: { $0.key == "club name" }),
              let speed = columns.firstIndex(where: { $0.key == "club speed" }), name < speed,
              !row[speed].isEmpty, Double(row[speed]) == nil else { return row }
        var joined = row
        joined.replaceSubrange(name...(name + extra), with: [row[name...(name + extra)].joined(separator: ", ")])
        return joined[speed].isEmpty || Double(joined[speed]) != nil ? joined : row
    }

    /// Garmin's 12-hour dates ("06/19/23 11:10:02 AM") put the month first,
    /// even in an export from a phone in Denmark.
    static func isMonthFirst(_ dates: [String]) -> Bool {
        dates.contains { $0.range(of: #"\d\s?[AP]M$"#, options: [.regularExpression, .caseInsensitive]) != nil }
    }
}
