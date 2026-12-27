import CryptoKit
import Foundation

/// Turns a player's own CSV files into the same rounds, sessions, shots and
/// handicap entries a TrackMan sync produces, so every page works on them.
///
/// Four kinds of file are recognized by their columns, in any order and any
/// mix: practice shots, rounds, holes, and handicap history. The columns
/// are listed in `docs/csv-import.md`.
public enum CSVImporter {
    /// Ids of imported rounds, sessions and handicap entries start with
    /// this, so they never collide with TrackMan's.
    public static let idPrefix = "file:"

    static let sessionPrefix = idPrefix + "session:"
    static let roundPrefix = idPrefix + "round:"
    static let handicapPrefix = idPrefix + "handicap:"

    public static func isImported(_ id: String) -> Bool { id.hasPrefix(idPrefix) }

    /// The "session id" an export writes: the id the session gets when that
    /// file is imported, so exporting and importing again finds the same one.
    public static func exportedSessionID(_ id: String) -> String {
        isImported(id) ? id : sessionPrefix + id
    }

    /// The date an imported handicap entry had in its file, which its id is
    /// made from. Nil for entries TrackMan synced.
    public static func importedHandicapDate(_ id: String) -> String? {
        id.hasPrefix(handicapPrefix) ? String(id.dropFirst(handicapPrefix.count)) : nil
    }

    public static func read(_ files: [ImportFile], options: ImportOptions = ImportOptions()) -> ImportResult {
        var reader = ImportReader(options: options)
        for file in files { reader.read(file) }
        return reader.finish()
    }
}

public struct ImportFile: Sendable, Equatable {
    public let name: String
    public let text: String

    public init(name: String, text: String) {
        self.name = name
        self.text = text
    }
}

/// What speeds and distances are measured in, for columns that don't say.
public struct ImportUnits: Sendable, Equatable {
    public enum Speed: String, CaseIterable, Sendable { case mph, metersPerSecond, kilometersPerHour }
    public enum Distance: String, CaseIterable, Sendable { case yards, meters }
    public var speed: Speed
    public var distance: Distance

    public init(speed: Speed = .mph, distance: Distance = .yards) {
        self.speed = speed
        self.distance = distance
    }

    var speedUnit: ImportUnit {
        switch speed {
        case .mph: return .mph
        case .metersPerSecond: return .metersPerSecond
        case .kilometersPerHour: return .kilometersPerHour
        }
    }

    var distanceUnit: ImportUnit { distance == .yards ? .yards : .meters }
}

public struct ImportOptions: Sendable {
    /// The player's answer for columns without units; nil to work it out.
    public var units: ImportUnits?
    /// When practice shots without a date were hit.
    public var sessionDate: Date?
    /// How to read 3/4/2026 when the file doesn't settle it; nil for the
    /// phone's region.
    public var dayFirst: Bool?
    public var calendar: Calendar

    public init(units: ImportUnits? = nil, sessionDate: Date? = nil, dayFirst: Bool? = nil, calendar: Calendar = .current) {
        self.units = units
        self.sessionDate = sessionDate
        self.dayFirst = dayFirst
        self.calendar = calendar
    }
}

public struct ImportResult: Sendable, Equatable {
    public enum Kind: Sendable, Equatable { case shots, rounds, holes, handicap }

    public struct FileReport: Sendable, Equatable, Identifiable {
        public let name: String
        /// Nil when the file couldn't be used; `problem` says why.
        public let kind: Kind?
        /// The app the file came from, when recognized.
        public let source: ImportSource?
        public let rows: Int
        public let skipped: Int
        public let problem: String?
        public let id: Int
    }

    public struct Session: Sendable, Equatable {
        public let activity: Activity
        public let strokes: [Stroke]
    }

    public let files: [FileReport]
    /// Oldest first, as are `rounds` and `handicaps`.
    public let sessions: [Session]
    public let rounds: [Scorecard]
    public let handicaps: [HandicapRecord]
    /// The units used for columns that don't name theirs; nil when every
    /// column does.
    public let assumedUnits: ImportUnits?
    /// Practice shots had no date, so `sessionDate` (or now) was used.
    public let needsSessionDate: Bool

    public var isEmpty: Bool { sessions.isEmpty && rounds.isEmpty && handicaps.isEmpty }
    public var shotCount: Int { sessions.reduce(0) { $0 + $1.strokes.count } }
}

// MARK: - Reader

struct ImportReader {
    let options: ImportOptions
    private var reports: [ImportResult.FileReport] = []
    private var sessions: [String: ImportResult.Session] = [:]
    private var rounds: [String: RoundDraft] = [:]
    private var handicaps: [String: HandicapRecord] = [:]
    private var assumedUnits: ImportUnits?
    private var needsSessionDate = false

    init(options: ImportOptions) { self.options = options }

    mutating func read(_ file: ImportFile) {
        guard let table = CSVTable(file.text) else {
            return report(file, problem: "This file is empty or isn't a CSV. In a spreadsheet, use Save as or Export and pick CSV.")
        }
        let sheet = Sheet(table: table, options: options)
        if sheet.isRoundShots {
            return report(file, problem: "Shots hit during rounds can't be imported yet, only practice shots.")
        }
        guard let kind = sheet.kind else {
            if sheet.isUnreadableLaunchMonitorFile {
                return report(file, problem: "This looks like a launch monitor export that isn't in English. Switch the app it came from (such as Garmin Golf) to English, then export it again.")
            }
            return report(file, problem: "Its columns don't match practice shots, rounds, holes or handicap history.")
        }
        let used: Int
        switch kind {
        case .shots: used = readShots(sheet, file: file)
        case .rounds: used = readRounds(sheet)
        case .holes: used = readHoles(sheet)
        case .handicap: used = readHandicaps(sheet)
        }
        if used == 0 {
            return report(file, problem: "None of its rows could be read. Check that it has dates and numbers.")
        }
        if let units = sheet.assumedUnits, assumedUnits == nil { assumedUnits = units }
        reports.append(.init(name: file.name, kind: kind, source: table.source, rows: used, skipped: table.rows.count - used,
                             problem: nil, id: reports.count))
    }

    private mutating func report(_ file: ImportFile, problem: String) {
        reports.append(.init(name: file.name, kind: nil, source: nil, rows: 0, skipped: 0, problem: problem, id: reports.count))
    }

    func finish() -> ImportResult {
        ImportResult(
            files: reports,
            sessions: sessions.values.sorted { ($0.activity.time ?? "", $0.activity.id) < ($1.activity.time ?? "", $1.activity.id) },
            rounds: rounds.map { $1.scorecard(id: CSVImporter.roundPrefix + $0) }
                .sorted { ($0.startedAt ?? "", $0.id) < ($1.startedAt ?? "", $1.id) },
            handicaps: handicaps.values.sorted { ($0.createdAt ?? "") < ($1.createdAt ?? "") },
            assumedUnits: assumedUnits,
            needsSessionDate: needsSessionDate
        )
    }

    // MARK: Practice shots

    /// A gap longer than this between shots starts a new session.
    private static let sessionGap: TimeInterval = 3 * 3600
    /// Summary lines some exports add under the shots.
    private static let summaryWords: Set<String> = ["average", "averages", "avg", "consistency", "deviation", "std dev", "std. dev.", "mean", "median"]

    private mutating func readShots(_ sheet: Sheet, file: ImportFile) -> Int {
        struct Group {
            var key: String
            /// The session's id, when the app exported this file.
            var id: String?
            var start: Date
            var last: Date
            var hasTime: Bool
            var strokes: [Stroke] = []
            /// The first and last shots as written in the file.
            var firstRow: [String] = []
            var lastRow: [String] = []
        }
        let sessionColumn = sheet.index(["session date", "session start", "session id", "session"])
        let idColumn = sheet.index(["session id"])
        let dateColumn = sheet.index(["session date", "session start", "date time", "date", "datetime", "timestamp", "shot time", "time"])
        let dates = sheet.dates(dateColumn)
        var groups: [Group] = []

        if !dates.contains(where: { $0 != nil }) {
            // No dates: one session, on the day in the file's name or the
            // day the player picked.
            let named = Self.date(inFileName: file.name, calendar: options.calendar)
            if named == nil { needsSessionDate = true }
            let start = named ?? options.sessionDate ?? Date()
            groups = [Group(key: "", start: start, last: start, hasTime: false)]
        }

        for (row, cells) in sheet.table.rows.enumerated() {
            if cells.contains(where: { Self.summaryWords.contains($0.lowercased()) }) { continue }
            guard let measurement = sheet.measurement(row) else { continue }
            var time: Date?
            if let parsed = dates[row] {
                time = parsed.hasTime ? parsed.date : nil
                let exportedID = idColumn.map { cells[$0] }.flatMap { $0.hasPrefix(CSVImporter.sessionPrefix) ? $0 : nil }
                let key = exportedID ?? sessionColumn.map { cells[$0] } ?? ""
                let sameDay = groups.last.map { options.calendar.isDate($0.last, inSameDayAs: parsed.date) } ?? false
                let near = groups.last.map { abs(parsed.date.timeIntervalSince($0.last)) <= Self.sessionGap } ?? false
                let continues = sessionColumn != nil
                    ? groups.last?.key == key
                    : (parsed.hasTime ? near : sameDay)
                if !continues {
                    groups.append(Group(key: key, id: exportedID, start: parsed.date, last: parsed.date, hasTime: parsed.hasTime))
                }
                groups[groups.count - 1].start = min(groups[groups.count - 1].start, parsed.date)
                groups[groups.count - 1].last = parsed.date
            }
            // An undated shot belongs with the ones above it.
            guard !groups.isEmpty else { continue }
            if groups[groups.count - 1].strokes.isEmpty { groups[groups.count - 1].firstRow = cells }
            groups[groups.count - 1].lastRow = cells
            groups[groups.count - 1].strokes.append(
                Stroke(time: time.map(Self.timestamp), club: sheet.club(row), measurement: measurement))
        }

        var used = 0
        for var group in groups where !group.strokes.isEmpty {
            // Some apps export the newest shot first.
            if let first = group.strokes.first?.time, let last = group.strokes.last?.time, first > last {
                group.strokes.reverse()
                group.firstRow = group.lastRow
            }
            // The first shot is part of the id, so two files from one day
            // stay two sessions, while a longer export of the same session
            // replaces the shorter one. Taken from the file's own text, so
            // reading it with other units still gives the same id.
            let id = group.id ?? "\(CSVImporter.sessionPrefix)\(stamp(group.start, hasTime: group.hasTime)):\(Self.fingerprint(group.firstRow))"
            used += group.strokes.count
            if let existing = sessions[id], existing.strokes.count >= group.strokes.count { continue }
            sessions[id] = .init(
                activity: Activity(typename: "ImportedSessionActivity", id: id, kind: "IMPORTED",
                                   time: Self.timestamp(group.start), strokeCount: group.strokes.count),
                strokes: group.strokes)
        }
        return used
    }

    private static func fingerprint(_ cells: [String]) -> String {
        SHA256.hash(data: Data(cells.joined(separator: "|").utf8)).prefix(4).map { String(format: "%02x", $0) }.joined()
    }

    private static func date(inFileName name: String, calendar: Calendar) -> Date? {
        guard let range = name.range(of: #"20\d{2}-\d{2}-\d{2}"#, options: .regularExpression) else { return nil }
        return ImportParsing.date(String(name[range]), dayFirst: false, calendar: calendar)?.date
    }

    /// A date as part of an id: only the day when the file gave no time, so
    /// importing it again in another time zone finds the same entry.
    private func stamp(_ date: Date, hasTime: Bool) -> String {
        if hasTime { return Self.timestamp(date) }
        let day = options.calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
    }

    static func timestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    // MARK: Rounds and holes

    private struct RoundRow {
        let key: String
        let date: Date
        let course: String?
    }

    /// The round a row belongs to: its id when the file has one, else the
    /// date and course. The same in rounds and holes files, so they join up.
    private func roundRow(_ sheet: Sheet, _ row: Int, dates: [ImportParsing.ParsedDate?]) -> RoundRow? {
        guard let parsed = dates[row] else { return nil }
        let course = sheet.text(row, ["course", "course name"])
        // An imported round that was exported keeps its id.
        let id = sheet.text(row, ["scorecard id", "round id"]).map {
            $0.hasPrefix(CSVImporter.roundPrefix) ? String($0.dropFirst(CSVImporter.roundPrefix.count)) : $0
        }
        return RoundRow(key: id ?? "\(stamp(parsed.date, hasTime: parsed.hasTime)):\((course ?? "").lowercased())",
                        date: parsed.date, course: course)
    }

    private static let roundDates = ["started at", "round date", "date", "played at", "played", "date time", "start time"]

    private mutating func readRounds(_ sheet: Sheet) -> Int {
        let dates = sheet.dates(sheet.index(Self.roundDates))
        var seen: [String: Int] = [:]
        var used = 0
        for row in sheet.table.rows.indices {
            guard let found = roundRow(sheet, row, dates: dates),
                  let gross = sheet.int(row, ["gross", "gross score", "score", "total score", "strokes", "total"]), gross > 0 else { continue }
            // Two rounds on one day at one course, with no time or id.
            seen[found.key, default: 0] += 1
            let count = seen[found.key] ?? 1
            let key = count == 1 ? found.key : "\(found.key)#\(count)"
            var draft = rounds[key] ?? RoundDraft(date: found.date, course: found.course)
            draft.course = draft.course ?? found.course
            draft.tee = sheet.text(row, ["tee", "tees", "tee name"])
            draft.gross = gross
            draft.par = sheet.int(row, ["par", "course par"])
            draft.net = sheet.int(row, ["net", "net score"])
            draft.toPar = sheet.int(row, ["to par", "vs par"])
            draft.holesPlayed = sheet.int(row, ["holes played", "holes"])
            draft.completed = sheet.text(row, ["completed", "is completed", "finished"]).flatMap(ImportParsing.bool)
            draft.out = sheet.int(row, ["front nine", "front 9", "front", "out"]).flatMap { $0 > 0 ? $0 : nil }
            draft.back = sheet.int(row, ["back nine", "back 9", "back", "in"]).flatMap { $0 > 0 ? $0 : nil }
            draft.courseHandicap = sheet.number(row, ["course handicap", "course hcp", "playing handicap"])
            draft.fairwaysHit = sheet.int(row, ["fairways hit", "fairways in regulation", "fir"])
            draft.fairwaysLeft = sheet.int(row, ["fairways left", "fairways missed left", "missed left"])
            draft.fairwaysRight = sheet.int(row, ["fairways right", "fairways missed right", "missed right"])
            draft.greens = sheet.int(row, ["greens in regulation", "greens hit", "gir", "greens"])
            draft.putts = sheet.int(row, ["putts", "total putts"])
            draft.eagles = sheet.int(row, ["eagles"])
            draft.birdies = sheet.int(row, ["birdies"])
            draft.pars = sheet.int(row, ["pars"])
            draft.bogeys = sheet.int(row, ["bogeys"])
            draft.doubles = sheet.int(row, ["double bogeys", "doubles"])
            draft.worse = sheet.int(row, ["worse", "triple bogeys or worse", "triples or worse"])
            draft.driveAverage = sheet.length(row, ["avg drive", "average drive", "drive average", "driving distance"])
            draft.driveMax = sheet.length(row, ["max drive", "longest drive", "drive max"])
            draft.topBallSpeed = sheet.speed(row, ["max ball speed", "top ball speed", "highest ball speed"])
            rounds[key] = draft
            used += 1
        }
        return used
    }

    private mutating func readHoles(_ sheet: Sheet) -> Int {
        let dates = sheet.dates(sheet.index(Self.roundDates))
        var used = 0
        var filled: [String: Set<Int>] = [:]
        for row in sheet.table.rows.indices {
            guard let found = roundRow(sheet, row, dates: dates),
                  let number = sheet.int(row, ["hole", "hole number", "hole no"]), (1...18).contains(number) else { continue }
            // Seeing a hole again means a second round that day.
            var key = found.key
            var count = 1
            while filled[key]?.contains(number) == true {
                count += 1
                key = "\(found.key)#\(count)"
            }
            filled[key, default: []].insert(number)

            let score = sheet.int(row, ["score", "gross score", "gross", "strokes"]).flatMap { $0 > 0 ? $0 : nil }
            let par = sheet.int(row, ["par"])
            let putts = sheet.int(row, ["putts"])
            var green = sheet.text(row, ["gir", "green in regulation", "greens in regulation"]).flatMap(ImportParsing.bool)
            if green == nil, let score, let par, let putts { green = score - putts <= par - 2 }
            let hole = Scorecard.Hole(
                holeNumber: number, par: par,
                strokeIndex: sheet.int(row, ["stroke index", "si", "hole handicap"]),
                distance: sheet.length(row, ["yards", "yardage", "meters", "metres", "distance", "length"]),
                grossScore: score, putts: putts, greenInRegulation: green)
            var draft = rounds[key] ?? RoundDraft(date: found.date, course: found.course)
            draft.course = draft.course ?? found.course
            draft.holes.removeAll { $0.holeNumber == number }
            draft.holes.append(hole)
            rounds[key] = draft
            used += 1
        }
        return used
    }

    // MARK: Handicap

    private mutating func readHandicaps(_ sheet: Sheet) -> Int {
        let dates = sheet.dates(sheet.index(["date", "revision date", "updated", "created at"]))
        var used = 0
        for row in sheet.table.rows.indices {
            guard let parsed = dates[row], let value = sheet.handicap(row) else { continue }
            let time = Self.timestamp(parsed.date)
            let id = "\(CSVImporter.handicapPrefix)\(stamp(parsed.date, hasTime: parsed.hasTime))"
            handicaps[id] = HandicapRecord(id: id, createdAt: time, hcpNew: value,
                                           scoreDifferential: sheet.number(row, ["score differential", "differential"]))
            used += 1
        }
        return used
    }
}

/// A round being put together from a rounds file, a holes file or both.
private struct RoundDraft {
    var date: Date
    var course: String?
    var tee: String?
    var gross, par, net, toPar, holesPlayed, out, back: Int?
    var completed: Bool?
    var courseHandicap: Double?
    var fairwaysHit, fairwaysLeft, fairwaysRight, greens, putts: Int?
    var eagles, birdies, pars, bogeys, doubles, worse: Int?
    var driveAverage, driveMax, topBallSpeed: Double?
    var holes: [Scorecard.Hole] = []

    init(date: Date, course: String?) {
        self.date = date
        self.course = course
    }

    /// What the rounds file says, with gaps filled from the holes.
    func scorecard(id: String) -> Scorecard {
        let holes = self.holes.sorted { ($0.holeNumber ?? 0) < ($1.holeNumber ?? 0) }
        let played = holes.filter { $0.grossScore != nil }
        /// A total over the played holes, only when every one has a value.
        func sum(_ value: (Scorecard.Hole) -> Int?, _ holes: [Scorecard.Hole]) -> Int? {
            let values = holes.compactMap(value)
            return values.isEmpty || values.count != holes.count ? nil : values.reduce(0, +)
        }
        func count(_ matches: (Int) -> Bool) -> Int? {
            let results = played.compactMap { hole in hole.par.flatMap { par in hole.grossScore.map { $0 - par } } }
            return results.isEmpty || results.count != played.count ? nil : results.filter(matches).count
        }
        let score = gross ?? sum(\.grossScore, played)
        let number = holesPlayed ?? (played.isEmpty ? Self.holeCount(par: par, gross: score) : played.count)
        var relative = toPar ?? sum({ hole in hole.par.flatMap { par in hole.grossScore.map { $0 - par } } }, played)
        if relative == nil, let score, let par, number == Self.holeCount(par: par, gross: score) { relative = score - par }
        // Without the side of each miss the app can't tell 7 of 14 from 7
        // of 7, so a hit count alone isn't used.
        let knowsMisses = fairwaysLeft != nil || fairwaysRight != nil
        let time = ImportReader.timestamp(date)
        return Scorecard(
            id: id, createdAt: time, startedAt: time,
            course: course.map { Scorecard.Course(displayName: $0) }, teeName: tee,
            par: par ?? sum(\.par, holes), numberOfHolesPlayed: number,
            isCompleted: completed ?? (number == 9 || number == 18),
            grossScore: score, netScore: net, toPar: relative,
            outScore: out ?? sum(\.grossScore, played.filter { ($0.holeNumber ?? 0) <= 9 }),
            inScore: back ?? sum(\.grossScore, played.filter { ($0.holeNumber ?? 0) > 9 }),
            courseHcp: courseHandicap,
            stat: Scorecard.Stat(
                driveAverage: driveAverage, driveMax: driveMax, highestBallSpeed: topBallSpeed,
                fairwayHitFairway: knowsMisses ? fairwaysHit : nil,
                fairwayHitLeft: knowsMisses ? fairwaysLeft : nil,
                fairwayHitRight: knowsMisses ? fairwaysRight : nil,
                greenInRegulation: greens ?? sum({ hole in hole.greenInRegulation.map { $0 ? 1 : 0 } }, played),
                numberOfPutts: putts ?? sum(\.putts, played),
                eagles: eagles ?? count { $0 <= -2 }, birdies: birdies ?? count { $0 == -1 },
                pars: pars ?? count { $0 == 0 }, bogeys: bogeys ?? count { $0 == 1 },
                doubleBogeys: doubles ?? count { $0 == 2 }, tripleBogeysOrWorse: worse ?? count { $0 >= 3 }),
            holes: holes)
    }

    /// 9 or 18, for a file that doesn't say.
    private static func holeCount(par: Int?, gross: Int?) -> Int? {
        if let par { return par > 45 ? 18 : 9 }
        return gross.map { $0 >= 60 ? 18 : 9 }
    }
}

// MARK: - Sheet

/// A table with its columns looked up by the names different apps use.
struct Sheet {
    let table: CSVTable
    let options: ImportOptions
    let units: ImportUnits
    /// Set when a speed or distance column doesn't name its unit.
    let assumedUnits: ImportUnits?

    private static let clubNames = ["club", "club type", "club name", "club id"]
    private static let handicapNames = ["handicap index", "handicap", "hcp", "index", "whs index"]

    /// `ShotMetric` names and the headers that mean them, first match wins.
    private static let metrics: [(ShotMetric, [String])] = [
        (.clubSpeed, ["club speed", "club head speed", "clubhead speed"]),
        (.ballSpeed, ["ball speed"]),
        (.smashFactor, ["smash factor", "smash"]),
        (.attackAngle, ["attack angle", "angle of attack", "aoa"]),
        (.clubPath, ["club path", "swing path", "path"]),
        (.faceAngle, ["face angle", "club face", "club face angle", "face to target"]),
        (.faceToPath, ["face to path"]),
        (.dynamicLoft, ["dynamic loft"]),
        (.launchAngle, ["launch angle", "vertical launch", "vertical launch angle", "launch"]),
        (.launchDirection, ["launch direction", "horizontal launch", "horizontal launch angle"]),
        (.spinRate, ["spin rate", "total spin", "spin", "backspin", "back spin"]),
        (.spinAxis, ["spin axis"]),
        (.carry, ["carry", "carry distance", "carry flat length", "carry length"]),
        (.total, ["total", "total distance", "est total flat length", "total flat length", "est total", "est total distance", "total length"]),
        (.carrySide, ["carry side", "side carry", "carry flat side", "carry deviation distance", "lateral carry", "offline"]),
        (.totalSide, ["total side", "side total", "est total flat side", "total flat side", "total deviation distance"]),
        (.curve, ["curve"]),
        (.maxHeight, ["max height", "max height height", "apex height", "apex", "peak height", "height"]),
        (.impactOffset, ["impact offset"]),
        (.impactHeight, ["impact height"]),
    ]
    private static let speeds: Set<ShotMetric> = [.clubSpeed, .ballSpeed]
    private static let distances: Set<ShotMetric> = [.carry, .total, .carrySide, .totalSide, .curve]

    private let columnsByKey: [String: Int]
    private var metricColumns: [ShotMetric: Int] = [:]

    init(table: CSVTable, options: ImportOptions) {
        self.table = table
        self.options = options
        let byKey = Dictionary(table.columns.enumerated().map { ($1.key, $0) }, uniquingKeysWith: { first, _ in first })
        columnsByKey = byKey
        var found: [ShotMetric: Int] = [:]
        for (metric, names) in Self.metrics {
            // A column that exists but is blank gives way to the next name.
            found[metric] = names.compactMap { byKey[$0] }.first { column in table.rows.contains { !$0[column].isEmpty } }
        }
        metricColumns = found

        let measured = found.filter { Self.speeds.contains($0.key) || Self.distances.contains($0.key) }.map(\.value)
        let roundColumns = ["avg drive", "average drive", "driving distance", "max drive", "longest drive", "max ball speed",
                            "distance", "length"].compactMap { byKey[$0] }
        let unlabelled = (measured + roundColumns).filter { table.columns[$0].unit == nil }
        // "clubSpeed" and "ballSpeed" spelled this way are TrackMan's own
        // field names, which are always meters per second and meters.
        let headers = Set(table.columns.map(\.header))
        let isTrackManAPI = headers.contains("ballSpeed") && headers.contains("smashFactor")
        if isTrackManAPI {
            units = ImportUnits(speed: .metersPerSecond, distance: .meters)
            assumedUnits = nil
        } else {
            units = options.units ?? Self.guess(table, ball: found[.ballSpeed], carry: found[.carry])
            assumedUnits = unlabelled.isEmpty ? nil : units
        }
    }

    /// Works out units from the hardest shots: a full swing carries about
    /// 3 meters per m/s of ball speed, 1.4 yards per mph, or 0.8 meters per km/h.
    private static func guess(_ table: CSVTable, ball: Int?, carry: Int?) -> ImportUnits {
        let labelledSpeed = ball.flatMap { table.columns[$0].unit }
        let labelledCarry = carry.flatMap { table.columns[$0].unit }
        if let labelledSpeed { return ImportUnits(speed: .mph, distance: labelledSpeed == .mph ? .yards : .meters) }
        if let labelledCarry { return ImportUnits(speed: .mph, distance: labelledCarry == .meters ? .meters : .yards) }
        guard let ball, let carry else { return ImportUnits() }
        let shots = table.rows.compactMap { row -> (ball: Double, carry: Double)? in
            guard let speed = ImportParsing.number(row[ball], decimalComma: table.decimalComma), speed > 0,
                  let distance = ImportParsing.number(row[carry], decimalComma: table.decimalComma), distance > 0 else { return nil }
            return (speed, distance)
        }.sorted { $0.ball > $1.ball }
        let hardest = shots.prefix(max(1, shots.count / 4)).map { $0.carry / $0.ball }.sorted()
        guard !hardest.isEmpty else { return ImportUnits() }
        let ratio = hardest[hardest.count / 2]
        if ratio > 2.1 { return ImportUnits(speed: .metersPerSecond, distance: .meters) }
        if ratio < 0.95 { return ImportUnits(speed: .kilometersPerHour, distance: .meters) }
        return ImportUnits()
    }

    /// Shots by hole, as the app's own round-shots.csv has them. They look
    /// like practice shots but would be counted as practice.
    var isRoundShots: Bool {
        index(["hole", "hole number", "hole no"]) != nil && index(["shot number"]) != nil
            && index(["score", "gross score", "gross", "strokes"]) == nil
    }

    /// Speeds and distances under names the app doesn't know: Garmin Golf
    /// writes its columns in the phone's language.
    var isUnreadableLaunchMonitorFile: Bool {
        metricColumns.isEmpty && table.columns.contains { $0.unit?.isSpeed == true }
            && table.columns.contains { $0.unit?.isLength == true }
    }

    /// What the file holds, from its columns.
    var kind: ImportResult.Kind? {
        func has(_ names: [String]) -> Bool { index(names) != nil }
        if has(["hole", "hole number", "hole no"]), has(["score", "gross score", "gross", "strokes"]) { return .holes }
        // Some scorecards call the golf club "Club".
        if has(["course", "course name", "holes played"]), has(["gross", "gross score", "score", "total score"]),
           metricColumns[.ballSpeed] == nil { return .rounds }
        let flight: [ShotMetric] = [.ballSpeed, .clubSpeed, .carry, .total]
        let measured = flight.filter { metricColumns[$0] != nil }.count
        if measured >= 1 && has(Self.clubNames) || measured >= 2 { return .shots }
        if has(["gross", "gross score", "score", "total score", "strokes", "total"]) { return .rounds }
        if has(Self.handicapNames) { return .handicap }
        return nil
    }

    // MARK: Cells

    func index(_ names: [String]) -> Int? { names.lazy.compactMap { columnsByKey[$0] }.first }

    /// The first of these columns that isn't blank in this row.
    func text(_ row: Int, _ names: [String]) -> String? {
        names.lazy.compactMap { columnsByKey[$0] }.map { table.rows[row][$0] }.first { !$0.isEmpty }
    }

    func number(_ row: Int, _ names: [String]) -> Double? {
        text(row, names).flatMap { ImportParsing.number($0, decimalComma: table.decimalComma) }
    }

    func int(_ row: Int, _ names: [String]) -> Int? {
        number(row, names).flatMap { abs($0) < 1_000_000 ? Int($0.rounded()) : nil }
    }

    func length(_ row: Int, _ names: [String]) -> Double? { converted(row, names, fallback: units.distanceUnit) }
    func speed(_ row: Int, _ names: [String]) -> Double? { converted(row, names, fallback: units.speedUnit) }

    private func converted(_ row: Int, _ names: [String], fallback: ImportUnit) -> Double? {
        guard let column = index(names) else { return nil }
        return value(row, column).map { $0 * (table.columns[column].unit ?? fallback).toSI }
    }

    private func value(_ row: Int, _ column: Int) -> Double? {
        ImportParsing.number(table.rows[row][column], decimalComma: table.decimalComma)
    }

    /// "12.4", or "+1.2" for a better-than-scratch golfer, stored as -1.2.
    func handicap(_ row: Int) -> Double? {
        guard let cell = text(row, Self.handicapNames),
              let value = ImportParsing.number(cell, decimalComma: table.decimalComma), abs(value) <= 54 else { return nil }
        return cell.hasPrefix("+") ? -value : value
    }

    func club(_ row: Int) -> String { ImportParsing.club(text(row, Self.clubNames) ?? "") }

    func dates(_ column: Int?) -> [ImportParsing.ParsedDate?] {
        guard let column else { return table.rows.map { _ in nil } }
        let cells = table.rows.map { $0[column] }
        let regionIsDayFirst = table.source == .garminGolf && GarminExport.isMonthFirst(cells)
            ? false : ImportParsing.regionIsDayFirst
        let dayFirst = ImportParsing.dayFirst(cells, fallback: options.dayFirst ?? regionIsDayFirst)
        return cells.map { ImportParsing.date($0, dayFirst: dayFirst, calendar: options.calendar) }
    }

    /// One shot in SI units, or nil for a row with no ball or club numbers.
    func measurement(_ row: Int) -> Stroke.Measurement? {
        func metric(_ metric: ShotMetric) -> Double? {
            guard let column = metricColumns[metric], let value = self.value(row, column) else { return nil }
            if let unit = table.columns[column].unit { return value * unit.toSI }
            if Self.speeds.contains(metric) { return value * units.speedUnit.toSI }
            if Self.distances.contains(metric) { return value * units.distanceUnit.toSI }
            switch metric {
            case .maxHeight:
                // Shown in feet wherever distances are in yards.
                return value * (units.distance == .yards ? ImportUnit.feet : .meters).toSI
            case .impactOffset, .impactHeight:
                // Millimeters, unless too small to be: TrackMan's raw data is in meters.
                return units.distance == .meters && abs(value) < 0.1 ? value : value * ImportUnit.millimeters.toSI
            default:
                return value
            }
        }
        let club = metric(.clubSpeed), ball = metric(.ballSpeed), carry = metric(.carry), total = metric(.total)
        guard club != nil || ball != nil || carry != nil || total != nil else { return nil }
        var smash = metric(.smashFactor)
        if smash == nil, let club, let ball, club > 0 { smash = ball / club }
        var faceToPath = metric(.faceToPath)
        if faceToPath == nil, let face = metric(.faceAngle), let path = metric(.clubPath) { faceToPath = face - path }
        return Stroke.Measurement(
            clubSpeed: club, ballSpeed: ball, smashFactor: smash, attackAngle: metric(.attackAngle),
            clubPath: metric(.clubPath), faceAngle: metric(.faceAngle), launchAngle: metric(.launchAngle),
            spinRate: metric(.spinRate), carry: carry, total: total, carrySide: metric(.carrySide),
            maxHeight: metric(.maxHeight), faceToPath: faceToPath, launchDirection: metric(.launchDirection),
            spinAxis: metric(.spinAxis), totalSide: metric(.totalSide), dynamicLoft: metric(.dynamicLoft),
            curve: metric(.curve), impactOffset: metric(.impactOffset), impactHeight: metric(.impactHeight))
    }
}
