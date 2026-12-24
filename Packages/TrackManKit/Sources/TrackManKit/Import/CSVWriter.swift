import Foundation

/// Builds a CSV file that spreadsheets and `CSVImporter` read: commas, a
/// header row, and quotes only around cells that need them.
public struct CSVWriter: Sendable {
    public private(set) var rowCount = 0
    public private(set) var text: String
    private let width: Int

    public init(columns: [String]) {
        width = columns.count
        text = Self.line(columns)
    }

    public mutating func add(_ cells: [String]) {
        assert(cells.count == width, "\(cells.count) cells for \(width) columns")
        text += Self.line(cells)
        rowCount += 1
    }

    private static func line(_ cells: [String]) -> String {
        cells.map(quoted).joined(separator: ",") + "\n"
    }

    private static func quoted(_ cell: String) -> String {
        guard cell.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) else { return cell }
        return "\"" + cell.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    // MARK: Cells

    public static func number(_ value: Int?) -> String { value.map(String.init) ?? "" }

    /// Up to two decimals with a decimal point, whatever the phone's region.
    /// `value` is in meters or meters per second; `unit` is what to write.
    public static func number(_ value: Double?, in unit: ImportUnit = .plain) -> String {
        guard let value, value.isFinite else { return "" }
        var text = String(format: "%.2f", value / unit.toSI)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text == "-0" ? "0" : text
    }

    /// "2026-10-03T10:00:00-04:00": the phone's local time, with its offset.
    public static func date(_ date: Date, timeZone: TimeZone = .current) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day()
            .timeZone(separator: .colon).time(includingFractionalSeconds: false))
    }
}
