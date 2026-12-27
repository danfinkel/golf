import Foundation
import SwiftData
import TrackManKit

/// Writes everything golf-related on this phone to files the player keeps:
/// CSVs with the column names the importer reads, plus the routines, grades,
/// pin distances and stars made in the app as JSON. Nothing is uploaded. The files
/// are described in `docs/data-export.md`.
enum DataExport {
    struct File: Identifiable, Sendable {
        let url: URL
        /// What's inside, like "214 practice shots".
        let summary: String
        var id: URL { url }
        var name: String { url.lastPathComponent }
    }

    /// Reads the store through its own context, so it can run off the main
    /// thread, and replaces the files from any earlier export.
    static func write(from container: ModelContainer) throws -> [File] {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Data export", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let context = ModelContext(container)
        return try contents(context: context).map { content in
            let url = folder.appendingPathComponent(content.name)
            try content.data.write(to: url, options: .atomic)
            return File(url: url, summary: content.summary)
        }
    }

    private struct Content {
        let name: String
        let summary: String
        let data: Data
    }

    /// One entry per file, leaving out files that would be empty.
    private static func contents(context: ModelContext) throws -> [Content] {
        let rounds = try context.fetch(FetchDescriptor<StoredRound>(sortBy: [SortDescriptor(\.date)]))
        let cards = rounds.map { (round: $0, holes: $0.holes) }
        let tables: [(name: String, noun: String, csv: CSVWriter)] = [
            ("practice-shots.csv", "practice shot", try practiceShots(context: context)),
            ("rounds.csv", "round", roundTable(rounds)),
            ("holes.csv", "hole", holeTable(cards)),
            ("round-shots.csv", "shot in rounds", roundShotTable(cards)),
            ("handicap.csv", "handicap update", try handicaps(context: context)),
        ]
        var files = tables.filter { $0.csv.rowCount > 0 }.map { table in
            Content(name: table.name, summary: count(table.csv.rowCount, table.noun), data: Data(table.csv.text.utf8))
        }
        if let routines = try practiceData(context: context) { files.append(routines) }
        return files
    }

    private static func count(_ number: Int, _ noun: String) -> String {
        let plural = noun == "shot in rounds" ? "shots in rounds" : noun + "s"
        return "\(number.formatted()) \(number == 1 ? noun : plural)"
    }

    // MARK: Practice

    private static func practiceShots(context: ModelContext) throws -> CSVWriter {
        var csv = CSVWriter(columns: [
            "session date", "session id", "session type", "shot number", "shot time", "club",
            "club speed (mph)", "ball speed (mph)", "smash factor", "attack angle (deg)", "club path (deg)",
            "face angle (deg)", "face to path (deg)", "dynamic loft (deg)", "launch angle (deg)",
            "launch direction (deg)", "spin rate (rpm)", "spin axis (deg)", "carry (yds)", "total (yds)",
            "carry side (yds)", "total side (yds)", "curve (yds)", "max height (ft)",
            "impact offset (mm)", "impact height (mm)",
        ])
        let shots = Dictionary(grouping: try context.fetch(FetchDescriptor<StoredShot>()), by: \.activityID)
        // TrackMan saves each round again as a session; those shots are in
        // round-shots.csv and aren't practice.
        let sessions = try context.fetch(FetchDescriptor<StoredActivity>(
            predicate: #Predicate { $0.roundID == nil }, sortBy: [SortDescriptor(\.date)]))
        for session in sessions {
            let date = CSVWriter.date(session.date)
            let id = CSVImporter.exportedSessionID(session.id)
            let label = session.label
            for (index, shot) in (shots[session.id] ?? []).inHitOrder.enumerated() {
                var row = [date, id, label, String(index + 1), CSVWriter.date(shot.date), shot.club]
                row += [
                    CSVWriter.number(shot.clubSpeed, in: .mph), CSVWriter.number(shot.ballSpeed, in: .mph),
                    CSVWriter.number(shot.smashFactor), CSVWriter.number(shot.attackAngle),
                    CSVWriter.number(shot.clubPath), CSVWriter.number(shot.faceAngle),
                    CSVWriter.number(shot.faceToPath), CSVWriter.number(shot.dynamicLoft),
                    CSVWriter.number(shot.launchAngle), CSVWriter.number(shot.launchDirection),
                ]
                row += [
                    CSVWriter.number(shot.spinRate), CSVWriter.number(shot.spinAxis),
                    CSVWriter.number(shot.carry, in: .yards), CSVWriter.number(shot.total, in: .yards),
                    CSVWriter.number(shot.carrySide, in: .yards), CSVWriter.number(shot.totalSide, in: .yards),
                    CSVWriter.number(shot.curve, in: .yards), CSVWriter.number(shot.maxHeight, in: .feet),
                    CSVWriter.number(shot.impactOffset, in: .millimeters),
                    CSVWriter.number(shot.impactHeight, in: .millimeters),
                ]
                csv.add(row)
            }
        }
        return csv
    }

    // MARK: Rounds

    private static func roundTable(_ rounds: [StoredRound]) -> CSVWriter {
        var csv = CSVWriter(columns: [
            "date", "round id", "course", "tee", "completed", "holes played", "par", "score", "net", "to par",
            "front nine", "back nine", "course handicap", "fairways hit", "fairways left", "fairways right",
            "greens hit", "putts", "average drive (yds)", "longest drive (yds)", "max ball speed (mph)",
            "eagles", "birdies", "pars", "bogeys", "double bogeys", "worse",
        ])
        for round in rounds {
            let par: Int? = if let gross = round.grossScore, let toPar = round.toPar { gross - toPar } else { nil }
            var row = [CSVWriter.date(round.date), round.id, round.courseName ?? "", round.teeName ?? "",
                       round.isCompleted ? "yes" : "no"]
            row += [round.holesPlayed, par, round.grossScore, round.netScore, round.toPar,
                    round.outScore, round.inScore].map(CSVWriter.number)
            row.append(CSVWriter.number(round.courseHandicap))
            row += [round.fairwaysHit, round.fairwaysLeft, round.fairwaysRight,
                    round.greensInRegulation, round.putts].map(CSVWriter.number)
            row += [CSVWriter.number(round.driveAverageMeters, in: .yards),
                    CSVWriter.number(round.driveMaxMeters, in: .yards),
                    CSVWriter.number(round.topBallSpeedMetersPerSecond, in: .mph)]
            row += [round.eagles, round.birdies, round.pars, round.bogeys, round.doubleBogeys,
                    round.triplesOrWorse].map(CSVWriter.number)
            csv.add(row)
        }
        return csv
    }

    private static func holeTable(_ cards: [(round: StoredRound, holes: [Scorecard.Hole])]) -> CSVWriter {
        var csv = CSVWriter(columns: ["date", "round id", "course", "hole", "par", "yards", "stroke index", "score", "putts", "gir"])
        for (round, holes) in cards {
            let start = [CSVWriter.date(round.date), round.id, round.courseName ?? ""]
            for hole in holes {
                let green = hole.greenInRegulation.map { $0 ? "yes" : "no" } ?? ""
                csv.add(start + [
                    CSVWriter.number(hole.holeNumber), CSVWriter.number(hole.par),
                    CSVWriter.number(hole.distance, in: .yards), CSVWriter.number(hole.strokeIndex),
                    CSVWriter.number(hole.grossScore), CSVWriter.number(hole.putts), green,
                ])
            }
        }
        return csv
    }

    private static func roundShotTable(_ cards: [(round: StoredRound, holes: [Scorecard.Hole])]) -> CSVWriter {
        var csv = CSVWriter(columns: [
            "date", "round id", "course", "hole", "shot number", "club", "from lie", "to lie", "result",
            "distance from pin (yds)", "club speed (mph)", "ball speed (mph)", "smash factor",
            "attack angle (deg)", "club path (deg)", "face angle (deg)", "face to path (deg)",
            "dynamic loft (deg)", "launch angle (deg)", "launch direction (deg)", "spin rate (rpm)",
            "spin axis (deg)", "carry (yds)", "total (yds)", "carry side (yds)", "curve (yds)",
            "max height (ft)", "impact offset (mm)", "impact height (mm)",
        ])
        for (round, holes) in cards {
            let start = [CSVWriter.date(round.date), round.id, round.courseName ?? ""]
            for hole in holes {
                for shot in hole.shots ?? [] {
                    let m = shot.measurement
                    var row = start + [CSVWriter.number(hole.holeNumber), CSVWriter.number(shot.shotNumber)]
                    row += [shot.club ?? "", shot.launchLie ?? "", shot.finalLie ?? "", shot.shotResult ?? ""]
                    row += [
                        CSVWriter.number(m?.distanceFromPin, in: .yards),
                        CSVWriter.number(m?.clubSpeed, in: .mph), CSVWriter.number(m?.ballSpeed, in: .mph),
                        CSVWriter.number(m?.smashFactor), CSVWriter.number(m?.attackAngle),
                        CSVWriter.number(m?.clubPath), CSVWriter.number(m?.faceAngle),
                        CSVWriter.number(m?.faceToPath), CSVWriter.number(m?.dynamicLoft),
                    ]
                    row += [
                        CSVWriter.number(m?.launchAngle), CSVWriter.number(m?.launchDirection),
                        CSVWriter.number(m?.spinRate), CSVWriter.number(m?.spinAxis),
                        CSVWriter.number(m?.carry, in: .yards), CSVWriter.number(m?.total ?? shot.total, in: .yards),
                        CSVWriter.number(m?.carrySide, in: .yards), CSVWriter.number(m?.curve, in: .yards),
                        CSVWriter.number(m?.maxHeight, in: .feet),
                        CSVWriter.number(m?.impactOffset, in: .millimeters),
                        CSVWriter.number(m?.impactHeight, in: .millimeters),
                    ]
                    csv.add(row)
                }
            }
        }
        return csv
    }

    // MARK: Handicap

    private static func handicaps(context: ModelContext) throws -> CSVWriter {
        var csv = CSVWriter(columns: ["date", "handicap", "score differential", "counted"])
        for entry in try context.fetch(FetchDescriptor<StoredHandicap>(sortBy: [SortDescriptor(\.date)])) {
            // A plus handicap is stored below zero and written "+1.2".
            let value = CSVWriter.number(abs(entry.value))
            csv.add([
                CSVImporter.importedHandicapDate(entry.id) ?? CSVWriter.date(entry.date),
                entry.value < 0 ? "+" + value : value,
                CSVWriter.number(entry.scoreDifferential),
                entry.isInAverage.map { $0 ? "yes" : "no" } ?? "",
            ])
        }
        return csv
    }

    // MARK: Made in the app

    /// What the player made here, which no other app has a format for.
    /// Distances, speeds and angles in drill targets are in the units the
    /// app shows.
    struct PracticeData: Codable {
        struct Routine: Codable {
            let id: UUID
            let name: String
            let createdAt: Date
            let drills: [Drill]
        }

        struct Result: Codable {
            let routineID: UUID
            let routineName: String
            let sessionID: String
            let sessionDate: Date
            let score: Double?
            let drillHitRates: [String: Double]
            let drills: [Drill]
            let coachNote: CoachNote?
        }

        struct TargetSession: Codable {
            let sessionID: String
            let theme: String?
            let targets: [TargetBlock]?
        }

        let routines: [Routine]
        let savedDrills: [Drill]
        let results: [Result]
        let targetPractice: [TargetSession]
        /// Ids as in rounds.csv and practice-shots.csv.
        let starredRounds: [String]
        let starredSessions: [String]
    }

    private static func practiceData(context: ModelContext) throws -> Content? {
        let routines = try context.fetch(FetchDescriptor<StoredRoutine>(sortBy: [SortDescriptor(\.createdAt)]))
        let drills = try context.fetch(FetchDescriptor<StoredDrill>(sortBy: [SortDescriptor(\.createdAt)]))
        let runs = try context.fetch(FetchDescriptor<StoredRoutineRun>(sortBy: [SortDescriptor(\.sessionDate)]))
        let targets = try context.fetch(FetchDescriptor<StoredTargetPractice>(sortBy: [SortDescriptor(\.activityID)]))
        let stars = try context.fetch(FetchDescriptor<StoredStar>(sortBy: [SortDescriptor(\.starredAt)])).map(\.itemID)
        // Only stars on what's here: one can outlast its round, after signing out.
        let roundIDs = Set(try context.fetch(FetchDescriptor<StoredRound>()).map(\.id))
        let sessionIDs = Set(try context.fetch(FetchDescriptor<StoredActivity>()).map(\.id))
        let starredRounds = stars.filter(roundIDs.contains)
        let starredSessions = stars.filter(sessionIDs.contains)
        guard !(routines.isEmpty && drills.isEmpty && runs.isEmpty && targets.isEmpty
                && starredRounds.isEmpty && starredSessions.isEmpty) else { return nil }

        // Session ids are written as in practice-shots.csv, so they match up.
        let data = PracticeData(
            routines: routines.map { .init(id: $0.id, name: $0.name, createdAt: $0.createdAt, drills: $0.drills) },
            savedDrills: drills.compactMap(\.drill),
            results: runs.map {
                .init(routineID: $0.routineID, routineName: $0.routineName,
                      sessionID: CSVImporter.exportedSessionID($0.activityID), sessionDate: $0.sessionDate,
                      score: $0.score, drillHitRates: $0.drillRates, drills: $0.drills, coachNote: $0.coachNote)
            },
            targetPractice: targets.map {
                .init(sessionID: CSVImporter.exportedSessionID($0.activityID), theme: $0.theme, targets: $0.blocks)
            },
            starredRounds: starredRounds,
            starredSessions: starredSessions.map(CSVImporter.exportedSessionID))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601

        var parts: [String] = []
        if !routines.isEmpty { parts.append(count(routines.count, "routine")) }
        if !drills.isEmpty { parts.append(count(drills.count, "saved drill")) }
        if !runs.isEmpty { parts.append(count(runs.count, "graded session")) }
        if !targets.isEmpty { parts.append(count(targets.count, "target practice session")) }
        let starred = starredRounds.count + starredSessions.count
        if starred > 0 { parts.append(count(starred, "star")) }
        return Content(name: "practice-routines.json", summary: parts.joined(separator: ", "), data: try encoder.encode(data))
    }
}
