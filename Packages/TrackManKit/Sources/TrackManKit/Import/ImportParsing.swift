import Foundation

/// Reads single cells: numbers, dates, yes/no and club names.
enum ImportParsing {
    /// "152.4", "1,234", "+5", "E", "2.3 R", "L 1.5". Left, closed and
    /// out-to-in are negative, as TrackMan has them.
    static func number(_ text: String, decimalComma: Bool = false) -> Double? {
        var cell = text.uppercased().replacingOccurrences(of: "\u{2212}", with: "-")
        if cell == "E" || cell == "EVEN" { return 0 }
        cell = decimalComma
            ? cell.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
            : cell.replacingOccurrences(of: ",", with: "")
        guard let range = cell.range(of: #"[-+]?(\d+\.?\d*|\.\d+)(E[-+]?\d+)?"#, options: .regularExpression),
              let value = Double(cell[range]) else { return nil }
        let side = (cell[..<range.lowerBound] + cell[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        return ["L", "LEFT", "C", "CLOSED", "O-I"].contains(side) ? -abs(value) : value
    }

    static func bool(_ text: String) -> Bool? {
        switch text.lowercased() {
        case "true", "yes", "y", "1", "x": return true
        case "false", "no", "n", "0": return false
        default: return nil
        }
    }

    // MARK: Dates

    struct ParsedDate: Equatable {
        let date: Date
        /// False for "12/1/2026", which is placed at noon.
        let hasTime: Bool
    }

    private static let numericDate = try! NSRegularExpression(pattern:
        #"^(\d{1,4})[-/.](\d{1,2})[-/.](\d{1,4})(?:[T, ]+(\d{1,2}):(\d{2})(?::(\d{2})(\.\d+)?)?\s*([AP]M)?\s*(Z|UTC|[-+]\d{2}:?\d{2})?)?$"#,
        options: .caseInsensitive)

    private static let wordyFormats = [
        "MMM d, yyyy h:mm a", "MMM d, yyyy HH:mm", "d MMM yyyy HH:mm", "MMM d, yyyy", "MMM d yyyy", "d MMM yyyy", "EEE, MMM d, yyyy",
    ]

    static func date(_ text: String, dayFirst: Bool, calendar: Calendar = .current) -> ParsedDate? {
        let range = NSRange(text.startIndex..., in: text)
        guard let match = numericDate.firstMatch(in: text, range: range) else {
            return wordyDate(text, calendar: calendar)
        }
        func part(_ index: Int) -> String? { Range(match.range(at: index), in: text).map { String(text[$0]) } }
        guard let a = part(1), let b = part(2).flatMap({ Int($0) }), let c = part(3),
              let first = Int(a), let last = Int(c) else { return nil }

        var parts = DateComponents()
        if a.count == 4 {
            parts.year = first
            parts.month = b
            parts.day = last
        } else {
            guard c.count == 4 || c.count == 2 else { return nil }
            let dotted = text.dropFirst(a.count).first == "." // 24.12.2026
            parts.year = c.count == 2 ? 2000 + last : last
            parts.month = dayFirst || dotted ? b : first
            parts.day = dayFirst || dotted ? first : b
        }
        guard let month = parts.month, let day = parts.day, (1...12).contains(month), (1...31).contains(day) else { return nil }

        var calendar = calendar
        guard let hourText = part(4), var hour = Int(hourText), let minute = part(5).flatMap({ Int($0) }) else {
            parts.hour = 12
            return calendar.date(from: parts).map { ParsedDate(date: $0, hasTime: false) }
        }
        if let half = part(8)?.uppercased() { hour = hour % 12 + (half == "PM" ? 12 : 0) }
        guard hour < 24, minute < 60 else { return nil }
        parts.hour = hour
        parts.minute = minute
        parts.second = part(6).flatMap { Int($0) } ?? 0
        if let zone = part(9), let seconds = offset(zone), let timeZone = TimeZone(secondsFromGMT: seconds) {
            calendar.timeZone = timeZone
        }
        return calendar.date(from: parts).map { ParsedDate(date: $0, hasTime: true) }
    }

    private static func offset(_ zone: String) -> Int? {
        if zone.uppercased() == "Z" || zone.uppercased() == "UTC" { return 0 }
        let digits = zone.filter(\.isNumber)
        guard digits.count == 4, let hours = Int(digits.prefix(2)), let minutes = Int(digits.suffix(2)) else { return nil }
        return (zone.hasPrefix("-") ? -1 : 1) * (hours * 3600 + minutes * 60)
    }

    private static func wordyDate(_ text: String, calendar: Calendar) -> ParsedDate? {
        guard text.contains(where: \.isLetter), text.contains(where: \.isNumber) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        for format in wordyFormats {
            formatter.dateFormat = format
            guard let date = formatter.date(from: text) else { continue }
            if format.contains("mm") { return ParsedDate(date: date, hasTime: true) }
            return ParsedDate(date: calendar.date(byAdding: .hour, value: 12, to: date) ?? date, hasTime: false)
        }
        return nil
    }

    /// Whether "3/4/2026" means 3 April. A day over 12 anywhere in the
    /// column settles it; otherwise `fallback` (the phone's region) does.
    static func dayFirst(_ cells: [String], fallback: Bool) -> Bool {
        for cell in cells {
            let numbers = cell.split(separator: " ").first?.split(whereSeparator: { "/-.".contains($0) }).compactMap { Int($0) } ?? []
            guard numbers.count == 3, numbers[0] < 32 else { continue }
            if numbers[0] > 12 { return true }
            if numbers[1] > 12 { return false }
        }
        return fallback
    }

    /// Whether the phone's region writes the day before the month.
    static var regionIsDayFirst: Bool {
        (DateFormatter.dateFormat(fromTemplate: "dM", options: 0, locale: .current) ?? "M/d").first == "d"
    }

    // MARK: Clubs

    /// TrackMan's club names ("7Iron", "PitchingWedge"), so imported shots
    /// line up with synced ones and with drills. Unknown clubs keep their name.
    static func club(_ text: String) -> String {
        let key = text.lowercased().filter { $0.isLetter || $0.isNumber }
        guard !key.isEmpty else { return "Unknown" }
        switch key {
        case "driver", "dr", "d", "1w", "1wood": return "Driver"
        case "pw", "pitchingwedge", "pitching", "pwedge": return "PitchingWedge"
        case "gw", "aw", "uw", "gapwedge", "approachwedge", "attackwedge", "utilitywedge": return "GapWedge"
        case "sw", "sandwedge": return "SandWedge"
        case "lw", "lobwedge": return "LobWedge"
        case "putter", "pt": return "Putter"
        default: break
        }
        let digits = key.filter(\.isNumber)
        let letters = key.filter(\.isLetter)
        if let number = Int(digits), (1...12).contains(number) {
            switch letters {
            case "i", "iron": return "\(number)Iron"
            case "w", "wood", "fw", "fairway", "fairwaywood": return "\(number)Wood"
            case "h", "hy", "hyb", "hybrid", "rescue", "utility", "u": return "\(number)Hybrid"
            default: break
            }
        }
        if let loft = Int(digits), (44...64).contains(loft), ["", "deg", "degree", "wedge", "w", "degreewedge", "degwedge"].contains(letters) {
            return "\(loft)Wedge"
        }
        return text.split(separator: " ").map { word in word.prefix(1).uppercased() + String(word.dropFirst()) }.joined()
    }
}
