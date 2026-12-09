import XCTest
@testable import TrackManKit

final class RoutineGradingTests: XCTestCase {
    private func drill(_ club: String, _ count: Int, _ targets: [DrillTarget] = [], name: String? = nil) -> Drill {
        Drill(name: name ?? club, club: club, shotCount: count, targets: targets)
    }

    /// A shot with carry and side given in yards.
    private func shot(_ club: String, carry: Double? = nil, side: Double? = nil, ftp: Double? = nil) -> ShotRecord {
        var values: [ShotMetric: Double] = [:]
        if let carry { values[.carry] = carry / Units.yardsPerMeter }
        if let side { values[.carrySide] = side / Units.yardsPerMeter }
        if let ftp { values[.faceToPath] = ftp }
        return ShotRecord(sessionID: "s", date: Date(), club: club, values: values)
    }

    func testTargetOutcomes() {
        let window = DrillTarget.window(.carry, 150, plusMinus: 5)
        XCTAssertEqual(window.outcome(displayValue: 145), .hit)
        XCTAssertEqual(window.outcome(displayValue: 155), .hit)
        XCTAssertEqual(window.outcome(displayValue: 144.9), .under)
        XCTAssertEqual(window.outcome(displayValue: 156), .over)
        XCTAssertEqual(DrillTarget.atLeast(.clubSpeed, 100).outcome(displayValue: 99), .under)
        XCTAssertEqual(DrillTarget.atMost(.spinRate, 3000).outcome(displayValue: 3100), .over)
        XCTAssertEqual(window.label, "Carry 150 ±5 yd")
        XCTAssertEqual(DrillTarget.window(.faceToPath, 0, plusMinus: 2).label, "Face to path 0 ±2°")
        XCTAssertEqual(DrillTarget.atLeast(.smashFactor, 1.45).label, "Smash factor ≥ 1.45")
    }

    func testMatchesInOrderByClub() {
        let drills = [drill("7Iron", 3), drill("Driver", 2)]
        let clubs = ["7Iron", "7Iron", "7Iron", "Driver", "Driver"]
        XCTAssertEqual(DrillMatcher.match(drills: drills, clubs: clubs), [0, 0, 0, 1, 1])
    }

    func testLeadingExtraShotsAreWarmUp() {
        let drills = [drill("7Iron", 2), drill("Driver", 2)]
        let clubs = ["PitchingWedge", "7Iron", "7Iron", "7Iron", "Driver", "Driver", "Driver"]
        // The first 7 iron and first driver are warm-ups; the wedge is outside.
        XCTAssertEqual(DrillMatcher.match(drills: drills, clubs: clubs), [nil, nil, 0, 0, nil, 1, 1])
    }

    func testSameClubLadderFillsDrillsInOrder() {
        let drills = [drill("SandWedge", 2), drill("SandWedge", 2), drill("PitchingWedge", 1)]
        let clubs = ["SandWedge", "SandWedge", "SandWedge", "SandWedge", "SandWedge", "PitchingWedge"]
        XCTAssertEqual(DrillMatcher.match(drills: drills, clubs: clubs), [nil, 0, 0, 1, 1, 2])
    }

    func testShortSessionAndMissingClub() {
        let drills = [drill("7Iron", 3), drill("5Wood", 2), drill("Driver", 2)]
        let clubs = ["7Iron", "Driver"]
        XCTAssertEqual(DrillMatcher.match(drills: drills, clubs: clubs), [0, 2])
    }

    func testEvaluation() {
        let drills = [
            drill("7Iron", 4, [.window(.carry, 150, plusMinus: 5)], name: "Stock"),
            drill("Driver", 2, [.window(.carrySide, 0, plusMinus: 10)], name: "Fairway"),
        ]
        let shots = [
            shot("7Iron", carry: 120), // warm-up, not assigned
            shot("7Iron", carry: 150), shot("7Iron", carry: 140), shot("7Iron", carry: 152), shot("7Iron", carry: 160),
            shot("Driver", side: 4), shot("Driver"), // second drive not measured
        ]
        let assignment = DrillMatcher.match(drills: drills, clubs: shots.map(\.club))
        XCTAssertEqual(assignment, [nil, 0, 0, 0, 0, 1, 1])
        let eval = RoutineGrader.evaluate(drills: drills, shots: shots, assignment: assignment)
        XCTAssertEqual(eval.unassignedShots, 1)
        XCTAssertEqual(eval.drills[0].hits, 2)
        XCTAssertEqual(eval.drills[0].graded, 4)
        XCTAssertEqual(eval.drills[0].targets[0].under, 1)
        XCTAssertEqual(eval.drills[0].targets[0].over, 1)
        XCTAssertEqual(eval.drills[0].targets[0].missSummary, "1 short, 1 long")
        XCTAssertEqual(eval.drills[1].graded, 1)
        XCTAssertEqual(eval.drills[1].hitRate, 1)
        XCTAssertEqual(eval.drills[1].shotOutcomes, [true, nil])
        // Each drill counts the same: (0.5 + 1) / 2.
        XCTAssertEqual(eval.score ?? 0, 0.75, accuracy: 1e-9)
        XCTAssertEqual(eval.weakest?.drill.name, "Stock")
        XCTAssertTrue(eval.facts.contains { $0.contains("2 of 4 hit (50%)") })
    }

    func testShotMustMeetEveryMeasuredTarget() {
        let d = drill("7Iron", 2, [.window(.carry, 150, plusMinus: 5), .window(.faceToPath, 0, plusMinus: 2)])
        let shots = [shot("7Iron", carry: 150, ftp: 3), shot("7Iron", carry: 151, ftp: -1)]
        let eval = RoutineGrader.evaluate(drills: [d], shots: shots, assignment: [0, 0])
        XCTAssertEqual(eval.drills[0].shotOutcomes, [false, true])
        XCTAssertEqual(eval.drills[0].missingShots, 0)
    }

    func testTrend() {
        let day = 86_400.0
        let trend = RoutineTrend(points: [
            RoutineRunPoint(id: "b", date: Date(timeIntervalSince1970: 2 * day), score: 0.6, drillRates: ["A": 0.6]),
            RoutineRunPoint(id: "a", date: Date(timeIntervalSince1970: day), score: 0.4, drillRates: ["A": 0.3, "B": 0.5]),
        ])
        XCTAssertEqual(trend.points.map(\.id), ["a", "b"])
        XCTAssertEqual(trend.change ?? 0, 0.2, accuracy: 1e-9)
        XCTAssertEqual(trend.best?.id, "b")
        XCTAssertEqual(trend.recentAverage() ?? 0, 0.5, accuracy: 1e-9)
        XCTAssertEqual(trend.drillChanges.map(\.name), ["A"])
    }

    func testLibraryTemplatesAreUsable() {
        XCTAssertFalse(DrillLibrary.routines.isEmpty)
        for routine in DrillLibrary.routines {
            XCTAssertFalse(routine.drills.isEmpty)
            for drill in routine.drills {
                XCTAssertFalse(drill.targets.isEmpty)
                XCTAssertTrue(DrillLibrary.clubs.contains(drill.club), drill.club)
            }
        }
        XCTAssertNotEqual(DrillLibrary.drills[0].copy().id, DrillLibrary.drills[0].id)
    }
}
