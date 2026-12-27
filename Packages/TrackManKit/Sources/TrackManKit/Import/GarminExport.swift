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

    /// Some exports write "06/19/23 11:10:02 AM", month first even on a phone
    /// in Denmark. Others follow the phone ("5/4/26 10:51:29" in the US,
    /// "26.11.23 12:58:41" in Germany), so only the padded form counts here.
    static func isMonthFirst(_ dates: [String]) -> Bool {
        let filled = dates.filter { !$0.isEmpty }
        return !filled.isEmpty && filled.allSatisfy {
            $0.range(of: #"^\d{2}/\d{2}/\d{2} \d{2}:\d{2}:\d{2} [AP]M$"#, options: .regularExpression) != nil
        }
    }
}
