import XCTest
@testable import TrackManKit

final class CSVImportTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    private func read(_ text: String, name: String = "test.csv", units: ImportUnits? = nil, sessionDate: Date? = nil) -> ImportResult {
        CSVImporter.read([ImportFile(name: name, text: text)],
                         options: ImportOptions(units: units, sessionDate: sessionDate, dayFirst: false, calendar: calendar))
    }

    private func date(_ iso: String) -> Date { TrackManDate.parse(iso)! }

    // MARK: Table

    func testQuotesLineEndingsAndByteOrderMark() throws {
        let table = try XCTUnwrap(CSVTable("\u{feff}date,course\r\n2026-01-02,\"Pine, \"\"Old\"\" Course\"\r\n\r\n"))
        XCTAssertEqual(table.columns.map(\.key), ["date", "course"])
        XCTAssertEqual(table.rows, [["2026-01-02", "Pine, \"Old\" Course"]])
    }

    func testHeaderSpellingsAndUnits() throws {
        let table = try XCTUnwrap(CSVTable("Ball Speed [mph],ball_speed_kph,ballSpeed,Carry Flat - Length (yds),avg_drive_yards,yards,in\n1,2,3,4,5,6,7"))
        XCTAssertEqual(table.columns.map(\.key),
                       ["ball speed", "ball speed", "ball speed", "carry flat length", "avg drive", "yards", "in"])
        XCTAssertEqual(table.columns.map(\.unit), [.mph, .kilometersPerHour, nil, .yards, .yards, .yards, nil])
    }

    func testDates() {
        func parse(_ text: String, dayFirst: Bool = false) -> Date? {
            ImportParsing.date(text, dayFirst: dayFirst, calendar: calendar)?.date
        }
        XCTAssertEqual(parse("2026-11-24T01:38:55.2193339Z"), date("2026-11-24T01:38:55Z"))
        XCTAssertEqual(parse("2026-08-02 14:54:24 +0000"), date("2026-08-02T14:54:24Z"))
        XCTAssertEqual(parse("12/1/26 9:05 PM"), date("2026-12-02T02:05:00Z"))
        XCTAssertEqual(parse("12/1/2026"), date("2026-12-01T17:00:00Z")) // noon in New York
        XCTAssertEqual(parse("3/4/2026", dayFirst: true), date("2026-04-03T16:00:00Z"))
        XCTAssertEqual(parse("24.12.2026"), date("2026-12-24T17:00:00Z"))
        XCTAssertEqual(parse("Dec 1, 2026"), date("2026-12-01T17:00:00Z"))
        XCTAssertNil(parse("13/13/2026"))
        XCTAssertNil(parse("7 Iron"))
        XCTAssertTrue(ImportParsing.dayFirst(["3/4/2026", "25/4/2026"], fallback: false))
        XCTAssertFalse(ImportParsing.dayFirst(["3/4/2026", "4/25/2026"], fallback: true))
    }

    func testNumbersAndClubs() {
        XCTAssertEqual(ImportParsing.number("1,234.5"), 1234.5)
        XCTAssertEqual(ImportParsing.number("152,4", decimalComma: true), 152.4)
        XCTAssertEqual(ImportParsing.number("2.3 L"), -2.3)
        XCTAssertEqual(ImportParsing.number("R 1.5"), 1.5)
        XCTAssertEqual(ImportParsing.number("E"), 0)
        XCTAssertNil(ImportParsing.number("-"))
        let clubs = ["7 Iron": "7Iron", "7i": "7Iron", "Iron 7": "7Iron", "3w": "3Wood", "4 Hybrid": "4Hybrid", "PW": "PitchingWedge",
                     "Pitching Wedge": "PitchingWedge", "driver": "Driver", "56°": "56Wedge", "7Iron": "7Iron",
                     "PitchingWedge": "PitchingWedge", "Mini Driver": "MiniDriver", "": "Unknown"]
        for (written, expected) in clubs { XCTAssertEqual(ImportParsing.club(written), expected, written) }
    }

    // MARK: Practice shots

    /// Field names and units as TrackMan's own data has them, one row per shot.
    func testTrackManFieldNamesAreMetric() throws {
        let result = read("""
        session_date,shot_number,club,clubSpeed,ballSpeed,smashFactor,launchAngle,spinRate,carry,total,carrySide,maxHeight
        2026-11-17T12:48:31.5359259Z,1,7Iron,35.5,47.0,1.32,17.1,6500,139.0,144.0,-2.5,27.0
        2026-11-17T12:48:31.5359259Z,2,7Iron,,46.1,,16.4,6400,136.2,141.9,1.5,26.1
        2026-11-19T18:00:00.0000000Z,1,Driver,44.6,65.1,1.46,12.5,2700,208.0,226.0,4.0,29.0
        """)
        XCTAssertEqual(result.sessions.count, 2)
        XCTAssertNil(result.assumedUnits)
        XCTAssertFalse(result.needsSessionDate)
        let first = try XCTUnwrap(result.sessions.first)
        XCTAssertEqual(first.strokes.count, 2)
        XCTAssertEqual(first.activity.strokeCount, 2)
        XCTAssertEqual(first.activity.date, date("2026-11-17T12:48:31Z"))
        XCTAssertTrue(CSVImporter.isImported(first.activity.id))
        XCTAssertTrue(Metrics.isFullSwing(typename: first.activity.typename, kind: first.activity.kind))
        XCTAssertEqual(first.strokes[0].measurement?.carry, 139.0)
        XCTAssertEqual(first.strokes[0].measurement?.ballSpeed, 47.0)
        XCTAssertEqual(first.strokes[0].measurement?.maxHeight, 27.0)
        XCTAssertNil(first.strokes[1].measurement?.clubSpeed)
    }

    /// Garmin Golf: a byte order mark and a units row; the club's own name is blank.
    func testUnitsRowUnderTheHeader() throws {
        let result = read("\u{feff}" + """
        Date,Player,Club Name,Club Type,Club Speed,Ball Speed,Launch Direction,Apex Height,Carry Distance,Carry Deviation Distance
        ,,,,[mph],[mph],[deg],[ft],[yds],[yds]
        08/02/26 2:54:24 PM,Pat,,7 Iron,80,106,-1.5,90,150,-4
        08/02/26 2:55:10 PM,Pat,,7 Iron,81,107,0.5,92,152,3
        """)
        XCTAssertNil(result.assumedUnits)
        let session = try XCTUnwrap(result.sessions.first)
        XCTAssertEqual(result.sessions.count, 1)
        let shot = try XCTUnwrap(session.strokes.first)
        XCTAssertEqual(shot.club, "7Iron")
        XCTAssertEqual(try XCTUnwrap(shot.measurement?.carry), 150 * 0.9144, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(shot.measurement?.ballSpeed), 106 * 0.44704, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(shot.measurement?.maxHeight), 90 * 0.3048, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(shot.measurement?.smashFactor), 1.325, accuracy: 0.001)
    }

    func testGarminExportIsRecognizedAndReadInFull() throws {
        let result = CSVImporter.read([ImportExamples.garmin], options: ImportOptions(dayFirst: false, calendar: calendar))
        let file = try XCTUnwrap(result.files.first)
        XCTAssertEqual(file.source, .garminGolf)
        XCTAssertEqual(file.rows, 8)
        XCTAssertEqual(file.skipped, 0)
        XCTAssertNil(result.assumedUnits)
        XCTAssertFalse(result.needsSessionDate)
        let session = try XCTUnwrap(result.sessions.first)
        XCTAssertEqual(result.sessions.count, 1)
        XCTAssertEqual(session.activity.date, date("2026-10-04T20:10:00Z"))
        XCTAssertEqual(session.strokes.map(\.club), Array(repeating: "7Iron", count: 4) + Array(repeating: "Driver", count: 4))
        let m = try XCTUnwrap(session.strokes.first?.measurement)
        XCTAssertEqual(try XCTUnwrap(m.clubSpeed), 80.4 * 0.44704, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(m.carry), 151.8 * 0.9144, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(m.total), 157 * 0.9144, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(m.maxHeight), 28.7 * 0.9144, accuracy: 0.001)
        XCTAssertEqual(m.attackAngle, -3.1)
        XCTAssertEqual(m.clubPath, 1.2)
        XCTAssertEqual(m.faceAngle, 0.4)
        XCTAssertEqual(m.faceToPath, -0.8)
        XCTAssertEqual(m.launchDirection, 0.6)
        XCTAssertEqual(m.spinRate, 6310, "Total spin, not backspin")
        XCTAssertEqual(m.spinAxis, -2.1)
        XCTAssertNotNil(m.carrySide)
        XCTAssertNotNil(m.totalSide)
        XCTAssertNil(CSVImporter.read([ImportExamples.files[0]]).files.first?.source)
    }

    /// Some exports have no club name column, and leave out what the R10
    /// didn't catch.
    func testGarminWithoutClubNamesAndWithGaps() throws {
        let result = read("""
        Date,Player,Club Type,Club Speed,Ball Speed,Smash Factor,Spin Rate Type,Carry Distance,Carry Deviation Distance
        ,,,[mph],[mph],,,[yds],[yds]
        05/23/26 08:27:28 AM,Pat,Pitching Wedge,,63.4,,Estimated,,
        05/23/26 08:27:41 AM,Pat,Pitching Wedge,52.1,60.5,1.16,Measured,60.8,6.9
        """)
        XCTAssertEqual(result.files.first?.source, .garminGolf)
        let strokes = try XCTUnwrap(result.sessions.first?.strokes)
        XCTAssertEqual(strokes.map(\.club), ["PitchingWedge", "PitchingWedge"])
        XCTAssertNil(strokes[0].measurement?.carry)
        XCTAssertNil(strokes[0].measurement?.clubSpeed)
        XCTAssertEqual(try XCTUnwrap(strokes[1].measurement?.carry), 60.8 * 0.9144, accuracy: 0.001)
    }

    /// Garmin doesn't quote a club name with a comma in it.
    func testGarminClubNameWithAComma() throws {
        let result = read("""
        Date,Player,Club Name,Club Type,Club Speed,Ball Speed,Carry Distance,Carry Deviation Distance
        ,,,,[mph],[mph],[yd],[yd]
        08/02/26 2:54:24 PM,Pat,M2, Tour, stiff,7 Iron,80,106,150,-4
        08/02/26 2:55:10 PM,Pat,M2,7 Iron,81,107,152,3
        08/02/26 2:56:10 PM,Pat,M2,7 Iron,82,108,154,3,
        """)
        let strokes = try XCTUnwrap(result.sessions.first?.strokes)
        XCTAssertEqual(strokes.map(\.club), ["7Iron", "7Iron", "7Iron"])
        let speeds = strokes.compactMap { $0.measurement?.clubSpeed }.map { ($0 / 0.44704).rounded() }
        XCTAssertEqual(speeds, [80, 81, 82])
        XCTAssertEqual(try XCTUnwrap(strokes[0].measurement?.carrySide), -4 * 0.9144, accuracy: 0.001)
    }

    /// Metric units as a Danish phone writes them, and the month first
    /// whatever the phone's region.
    func testGarminMetricUnitsAndMonthFirstDates() throws {
        let text = """
        Date,Player,Club Name,Club Type,Club Speed,Ball Speed,Carry Distance,Carry Deviation Distance
        ,,,,[km/t],[km/t],[m],[m]
        08/02/26 02:54:24 PM,Pat,,7 Iron,133.8134490966790,170.5,141.3203125,-4
        """
        let result = CSVImporter.read([ImportFile(name: "g.csv", text: text)], options: ImportOptions(calendar: calendar))
        XCTAssertNil(result.assumedUnits)
        let session = try XCTUnwrap(result.sessions.first)
        XCTAssertEqual(session.activity.date, date("2026-08-02T18:54:24Z"))
        let m = try XCTUnwrap(session.strokes.first?.measurement)
        XCTAssertEqual(try XCTUnwrap(m.clubSpeed), 133.813449 / 3.6, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(m.carry), 141.3203125, accuracy: 0.001)
        XCTAssertTrue(GarminExport.isMonthFirst(["08/02/26 02:54:24 PM", ""]))
        XCTAssertFalse(GarminExport.isMonthFirst(["8/2/26 14:54:24"]))
        XCTAssertFalse(GarminExport.isMonthFirst(["2/8/26 2:54:24 pm"]), "Australia writes the day first")
        XCTAssertFalse(GarminExport.isMonthFirst([]))
    }

    func testExportInAnotherLanguageSaysWhatToDo() throws {
        let result = read("""
        Datum,Spieler,Schlägertyp,Schlägergeschwindigkeit,Ballgeschwindigkeit,Carry-Distanz
        ,,,[km/h],[km/h],[m]
        02.08.26 14:54:24,Pat,Eisen 7,128,170,137
        """)
        XCTAssertTrue(result.isEmpty)
        XCTAssertTrue(try XCTUnwrap(result.files.first?.problem).contains("English"))
    }

    /// TrackMan's PC software: "sep=" line, long names, summary rows, sides
    /// as letters, and European numbers.
    func testSemicolonsDecimalCommasAndSummaryRows() throws {
        let result = read("""
        sep=;
        Date;Club;Club Speed [km/h];Ball Speed [km/h];Carry Flat - Length [m];Carry Flat - Side [m]
        24.12.2026 10:00;7 Iron;128,5;170,2;137,2;3,1 L
        24.12.2026 10:01;7 Iron;129,0;171,9;138,8;1,0 R
        ;Average;128,8;171,1;138,0;1,1 L
        """)
        XCTAssertEqual(result.shotCount, 2)
        XCTAssertEqual(result.files.first?.skipped, 1)
        let m = try XCTUnwrap(result.sessions.first?.strokes.first?.measurement)
        XCTAssertEqual(try XCTUnwrap(m.carry), 137.2, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(m.carrySide), -3.1, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(m.ballSpeed), 170.2 / 3.6, accuracy: 0.001)
    }

    func testUnlabelledUnitsAreGuessedAndCanBeOverridden() throws {
        let yards = "date,club,ball speed,carry\n2026-10-01,Driver,146,232\n2026-10-01,7 Iron,106,152"
        XCTAssertEqual(read(yards).assumedUnits, ImportUnits(speed: .mph, distance: .yards))
        let metric = "date,club,ball speed,carry\n2026-10-01,Driver,65.3,212\n2026-10-01,7 Iron,47.4,139"
        XCTAssertEqual(read(metric).assumedUnits, ImportUnits(speed: .metersPerSecond, distance: .meters))
        let kmh = "date,club,ball speed,carry\n2026-10-01,Driver,235,190\n2026-10-01,7 Iron,170,139"
        XCTAssertEqual(read(kmh).assumedUnits, ImportUnits(speed: .kilometersPerHour, distance: .meters))
        let chosen = read(yards, units: ImportUnits(speed: .mph, distance: .meters))
        XCTAssertEqual(chosen.sessions.first?.strokes.first?.measurement?.carry, 232)
        XCTAssertEqual(chosen.sessions.first?.activity.id, read(yards).sessions.first?.activity.id)
    }

    func testShotsWithoutDates() throws {
        let text = "club,ball speed (mph),carry (yds)\n7 Iron,106,152\n7 Iron,107,154"
        let picked = date("2026-10-05T16:00:00Z")
        let result = read(text, sessionDate: picked)
        XCTAssertTrue(result.needsSessionDate)
        XCTAssertEqual(result.sessions.first?.activity.date, picked)
        let named = read(text, name: "Session 2026-10-07.csv")
        XCTAssertFalse(named.needsSessionDate)
        XCTAssertEqual(named.sessions.first?.activity.date, date("2026-10-07T16:00:00Z"))
    }

    func testShotTimesSplitIntoSessions() {
        let result = read("""
        date,club,carry (yds)
        2026-10-01 09:00,7 Iron,150
        2026-10-01 09:02,7 Iron,151
        2026-10-01 17:30,7 Iron,152
        2026-10-02 09:00,7 Iron,153
        """)
        XCTAssertEqual(result.sessions.map(\.strokes.count), [2, 1, 1])
    }

    func testSameFileAgainGivesTheSameIDs() {
        let files = ImportExamples.files
        let first = CSVImporter.read(files), second = CSVImporter.read(files + files)
        XCTAssertEqual(first.sessions, second.sessions)
        XCTAssertEqual(first.rounds, second.rounds)
        XCTAssertEqual(first.handicaps, second.handicaps)
    }

    // MARK: Rounds, holes, handicap

    func testRoundsAndHolesFilesJoinUp() throws {
        let rounds = """
        started_at,course,tee,holes_played,completed,par,gross,net,to_par,front_nine,back_nine,course_handicap,fairways_hit,fairways,greens_in_regulation,putts,putts_per_hole,avg_drive_yards,max_drive_yards,max_ball_speed_mph,scorecard_id
        2026-11-23T11:26:56.6687807Z,Example Links,Blue,3,False,72,13,10,+1,13,0,18,1,2,1,5,1.7,199.1,210.5,117.7,abc
        """
        let holes = """
        started_at,course,scorecard_id,hole,par,score,to_par,net,putts,gir,yards,stroke_index,handicap_strokes
        2026-11-23T11:26:56.6687807Z,Example Links,abc,1,4,4,0,3,2,True,380.0,7,1
        2026-11-23T11:26:56.6687807Z,Example Links,abc,2,5,6,1,5,2,False,510.0,1,1
        2026-11-23T11:26:56.6687807Z,Example Links,abc,3,3,3,0,2,1,False,165.0,15,1
        2026-11-23T11:26:56.6687807Z,Example Links,abc,4,4,,,,,,350.0,3,1
        """
        let result = CSVImporter.read([ImportFile(name: "h.csv", text: holes), ImportFile(name: "r.csv", text: rounds)],
                                      options: ImportOptions(calendar: calendar))
        XCTAssertEqual(result.files.map(\.kind), [.holes, .rounds])
        XCTAssertNil(result.assumedUnits)
        let round = try XCTUnwrap(result.rounds.first)
        XCTAssertEqual(result.rounds.count, 1)
        XCTAssertEqual(round.grossScore, 13)
        XCTAssertEqual(round.toPar, 1)
        XCTAssertEqual(round.isCompleted, false)
        XCTAssertEqual(round.numberOfHolesPlayed, 3)
        XCTAssertEqual(round.outScore, 13)
        XCTAssertNil(round.inScore)
        XCTAssertEqual(round.holes?.count, 4)
        XCTAssertEqual(round.stat?.pars, 2)
        XCTAssertEqual(round.stat?.bogeys, 1)
        XCTAssertNil(round.stat?.fairwayHitFairway, "Misses aren't known, so 1 hit would read as 100%")
        XCTAssertEqual(try XCTUnwrap(round.stat?.driveAverage), 199.1 * 0.9144, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(round.holes?.first?.distance), 380 * 0.9144, accuracy: 0.001)
    }

    func testARoundFromHolesAlone() throws {
        let result = CSVImporter.read([ImportExamples.files[2]])
        let round = try XCTUnwrap(result.rounds.first)
        XCTAssertEqual(round.grossScore, 41)
        XCTAssertEqual(round.par, 36)
        XCTAssertEqual(round.toPar, 5)
        XCTAssertEqual(round.numberOfHolesPlayed, 9)
        XCTAssertEqual(round.isCompleted, true)
        XCTAssertEqual(round.stat?.numberOfPutts, 16)
        XCTAssertEqual(round.stat?.greenInRegulation, 3)
    }

    func testTwoRoundsOnOneDay() {
        let result = read("date,course,score\n2026-10-01,Links,88\n2026-10-01,Links,85")
        XCTAssertEqual(result.rounds.compactMap(\.grossScore).sorted(), [85, 88])
        XCTAssertEqual(result.rounds.map(\.numberOfHolesPlayed), [18, 18])
    }

    func testHandicapHistory() {
        let result = read("Date,Handicap Index\n2026-10-01,12.4\n2026-09-01,+1.2")
        XCTAssertEqual(result.handicaps.map(\.hcpNew), [-1.2, 12.4])
    }

    func testExamplesAllImport() {
        let result = CSVImporter.read(ImportExamples.files)
        XCTAssertEqual(result.files.map(\.kind), [.shots, .rounds, .holes, .handicap])
        XCTAssertEqual(result.files.map(\.skipped), [0, 0, 0, 0])
        XCTAssertEqual(result.shotCount, 12)
        XCTAssertEqual(result.sessions.count, 1)
        XCTAssertEqual(result.rounds.count, 3)
        XCTAssertEqual(result.rounds.last?.holes?.count, 9)
        XCTAssertEqual(result.handicaps.count, 3)
        XCTAssertNil(result.assumedUnits)
    }

    func testFilesThatCantBeUsedSayWhy() {
        let result = CSVImporter.read([ImportFile(name: "a.csv", text: ""), ImportFile(name: "b.csv", text: "name,age\nPat,40")])
        XCTAssertTrue(result.isEmpty)
        XCTAssertEqual(result.files.map(\.kind), [nil, nil])
        XCTAssertFalse(result.files.contains { $0.problem == nil })
    }

    func testImportedHandicapsMakeNoCountedClaims() {
        let rounds = [HandicapRounds.Round(id: "a", date: date("2026-10-02T14:00:00Z")),
                      HandicapRounds.Round(id: "b", date: date("2026-10-20T14:00:00Z"))]
        let updates = [HandicapRounds.Update(id: "u", date: date("2026-10-01T18:00:00Z"), isInAverage: nil)]
        XCTAssertTrue(HandicapRounds.statuses(rounds: rounds, updates: updates).isEmpty)
    }

    // MARK: The app's own export

    func testWrittenCellsReadBack() throws {
        XCTAssertEqual(CSVWriter.number(44.704, in: .mph), "100")
        XCTAssertEqual(CSVWriter.number(-0.001), "0")
        XCTAssertEqual(CSVWriter.number(1.456), "1.46")
        XCTAssertEqual(CSVWriter.number(Double.nan), "")
        XCTAssertEqual(CSVWriter.number(nil as Int?), "")
        let written = CSVWriter.date(date("2026-10-03T14:00:00Z"), timeZone: calendar.timeZone)
        XCTAssertEqual(written, "2026-10-03T10:00:00-04:00")
        XCTAssertEqual(ImportParsing.date(written, dayFirst: false, calendar: calendar)?.date, date("2026-10-03T14:00:00Z"))

        var csv = CSVWriter(columns: ["date", "course"])
        csv.add([written, "Pine, \"Old\" Course"])
        XCTAssertEqual(try XCTUnwrap(CSVTable(csv.text)).rows, [[written, "Pine, \"Old\" Course"]])
    }

    func testExportedIdsAreKept() throws {
        let shots = read("""
        session date,session id,club,carry (yds)
        2026-10-03T10:00:00-04:00,file:session:abc,7Iron,150
        2026-10-03T10:00:00-04:00,file:session:def,7Iron,151
        """)
        XCTAssertEqual(Set(shots.sessions.map(\.activity.id)), ["file:session:abc", "file:session:def"])
        let rounds = read("""
        date,round id,course,score
        2026-10-03T12:00:00-04:00,file:round:2026-10-03:pine,Pine,85
        2026-10-04T12:00:00-04:00,xyz,Pine,84
        """)
        XCTAssertEqual(rounds.rounds.map(\.id), ["file:round:2026-10-03:pine", "file:round:xyz"])
    }

    func testRoundShotsAreNotTakenForPractice() {
        let result = read("""
        date,round id,course,hole,shot number,club,ball speed (mph),carry (yds)
        2026-10-03T12:00:00-04:00,xyz,Pine,1,1,Driver,145,230
        """)
        XCTAssertTrue(result.isEmpty)
        XCTAssertNotNil(result.files.first?.problem)
    }
}
