import Foundation

/// A CSV file split into a header and rows. Reads what launch monitor apps
/// and spreadsheets write: commas, semicolons or tabs, quoted cells, a byte
/// order mark, a leading "sep=;" line, any line ending, and a row of units
/// under the header.
public struct CSVTable: Sendable, Equatable {
    public let columns: [CSVColumn]
    /// Cells per row, padded or cut to the number of columns.
    public let rows: [[String]]
    /// Numbers use a decimal comma ("152,4"), as European exports do.
    public let decimalComma: Bool
    /// The app that wrote the file, when its columns give it away.
    public let source: ImportSource?

    public init?(_ text: String) {
        var text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        while text.hasPrefix("\u{feff}") { text.removeFirst() }

        var delimiter: Character?
        let firstLine = text.prefix { $0 != "\n" }
        if firstLine.lowercased().hasPrefix("sep="), let separator = firstLine.dropFirst(4).first {
            delimiter = separator
            text = String(text.dropFirst(firstLine.count + 1))
        }
        let separator = delimiter ?? Self.delimiter(in: text)

        var lines = Self.split(text, delimiter: separator).filter { row in row.contains { !$0.isEmpty } }
        guard lines.count > 1 else { return nil }
        let headers = lines.removeFirst()
        var units: [ImportUnit?] = []
        if Self.isUnitsRow(lines[0]) { units = lines.removeFirst().map(ImportUnit.init) }

        let columns = headers.enumerated().map { index, header in
            CSVColumn(header: header, unitCell: index < units.count ? units[index] : nil)
        }
        self.columns = columns
        source = GarminExport.matches(columns) ? .garminGolf : nil
        let width = headers.count
        let cells: [[String]] = lines.map { line in
            let line = GarminExport.rejoinClubName(line, columns: columns)
            return Array((line + Array(repeating: "", count: max(0, width - line.count))).prefix(width))
        }
        let hasCommaNumbers = cells.contains { row in
            row.contains { $0.range(of: #"^[-+]?\d+,\d+$"#, options: .regularExpression) != nil }
        }
        rows = cells
        decimalComma = separator != "," && hasCommaNumbers
    }

    /// File bytes as text. Spreadsheets save UTF-8, UTF-16 or the older
    /// Windows encoding.
    public static func text(from data: Data) -> String? {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16)
        }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
    }

    private static func delimiter(in text: String) -> Character {
        let header = text.split(separator: "\n").first { !$0.allSatisfy(\.isWhitespace) } ?? ""
        let candidates: [Character] = [",", ";", "\t"]
        let counts = candidates.map { candidate in split(String(header), delimiter: candidate).first?.count ?? 0 }
        let best = counts.max() ?? 0
        return counts.firstIndex(of: best).map { candidates[$0] } ?? ","
    }

    private static func split(_ text: String, delimiter: Character) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var cell = ""
        var quoted = false
        var index = text.startIndex
        func trimmed(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines) }
        while index < text.endIndex {
            let character = text[index]
            let next = text.index(after: index)
            if quoted {
                if character != "\"" {
                    cell.append(character)
                } else if next < text.endIndex, text[next] == "\"" {
                    cell.append("\"")
                    index = text.index(after: next)
                    continue
                } else {
                    quoted = false
                }
            } else if character == "\"", cell.allSatisfy(\.isWhitespace) {
                quoted = true
                cell = ""
            } else if character == delimiter {
                row.append(trimmed(cell))
                cell = ""
            } else if character == "\n" {
                row.append(trimmed(cell))
                rows.append(row)
                row = []
                cell = ""
            } else {
                cell.append(character)
            }
            index = next
        }
        if !cell.isEmpty || !row.isEmpty {
            row.append(trimmed(cell))
            rows.append(row)
        }
        return rows
    }

    /// "[mph],[deg],[yds]" under the header, as Garmin and TrackMan write.
    private static func isUnitsRow(_ row: [String]) -> Bool {
        let filled = row.filter { !$0.isEmpty }
        guard !filled.contains(where: { Double($0) != nil }) else { return false }
        return filled.filter { ImportUnit($0) != nil }.count >= 2
    }
}

/// A unit written in a header or a units row.
public enum ImportUnit: Sendable, Equatable {
    case mph, metersPerSecond, kilometersPerHour
    case yards, meters, feet, inches, centimeters, millimeters
    /// Degrees, rpm and the like, which need no conversion.
    case plain

    public init?(_ text: String) {
        let key = text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[](){} ."))
        switch key {
        case "mph", "mi/h": self = .mph
        case "m/s", "mps", "ms": self = .metersPerSecond
        case "km/h", "kph", "kmh", "kmph", "km/t": self = .kilometersPerHour
        case "yd", "yds", "yard", "yards": self = .yards
        case "m", "meter", "meters", "metre", "metres": self = .meters
        case "ft", "feet", "foot": self = .feet
        case "in", "inch", "inches": self = .inches
        case "cm": self = .centimeters
        case "mm": self = .millimeters
        case "deg", "degs", "degree", "degrees", "°", "rpm", "%": self = .plain
        default: return nil
        }
    }

    public var isSpeed: Bool { [.mph, .metersPerSecond, .kilometersPerHour].contains(self) }
    public var isLength: Bool { [.yards, .meters, .feet, .inches, .centimeters, .millimeters].contains(self) }

    /// Multiply by this to get meters or meters per second.
    public var toSI: Double {
        switch self {
        case .mph: return 0.44704
        case .kilometersPerHour: return 1 / 3.6
        case .yards: return 0.9144
        case .feet: return 0.3048
        case .inches: return 0.0254
        case .centimeters: return 0.01
        case .millimeters: return 0.001
        case .metersPerSecond, .meters, .plain: return 1
        }
    }
}

public struct CSVColumn: Sendable, Equatable {
    /// As written in the file.
    public let header: String
    /// Lowercase words with the unit taken off: "Ball Speed [mph]",
    /// "ball_speed_mph" and "ballSpeed" are all "ball speed".
    public let key: String
    public let unit: ImportUnit?

    init(header: String, unitCell: ImportUnit?) {
        self.header = header
        var name = header
        var unit = unitCell
        // "Carry (yds)" or "Carry [yds]". Other bracketed notes just go.
        while let open = name.firstIndex(where: { $0 == "[" || $0 == "(" }) {
            let close = name[open...].firstIndex { $0 == "]" || $0 == ")" } ?? name.index(before: name.endIndex)
            if unit == nil { unit = ImportUnit(String(name[open...close])) }
            name.removeSubrange(open...close)
        }
        var words = Self.words(name)
        // "avg_drive_yards": a trailing unit, unless it's the whole name.
        if words.count > 1, let last = words.last, last != "in", let trailing = ImportUnit(last) {
            if unit == nil { unit = trailing }
            words.removeLast()
        } else if words.count == 1, words[0] == "yardage" || words[0] == "yards" {
            unit = unit ?? .yards
        } else if words == ["meters"] || words == ["metres"] {
            unit = unit ?? .meters
        }
        key = words.joined(separator: " ")
        self.unit = unit
    }

    private static func words(_ name: String) -> [String] {
        var spaced = ""
        var previous: Character?
        for character in name {
            if character.isUppercase, let previous, previous.isLowercase || previous.isNumber { spaced.append(" ") }
            spaced.append(character.isLetter || character.isNumber ? character : " ")
            previous = character
        }
        return spaced.lowercased().split(separator: " ").map(String.init)
    }
}
