import XCTest
@testable import TrackManKit

/// Meters per yard, so test distances can be written in yards.
private let m = 1 / Units.yardsPerMeter

final class PracticeVsCourseTests: XCTestCase {

    func testPearson() {
        XCTAssertEqual(PracticeVsCourse.pearson([1, 2, 3, 4], [2, 4, 6, 8])!, 1, accuracy: 1e-9)
        XCTAssertEqual(PracticeVsCourse.pearson([1, 2, 3, 4], [8, 6, 4, 2])!, -1, accuracy: 1e-9)
        XCTAssertNil(PracticeVsCourse.pearson([1, 1, 1], [1, 2, 3]))
        XCTAssertEqual(PracticeVsCourse.strength(-0.5), "a moderate link")
    }

    func testDriveComparisonUsesDriverTeeShotsOnLongHoles() {
        let practice = [250.0, 260, 270].map {
            ShotRecord(sessionID: "s", date: Date(), club: "Driver", values: [.carry: $0 * m, .ballSpeed: 70, .carrySide: 3])
        } + [ShotRecord(sessionID: "s", date: Date(), club: "7Iron", values: [.carry: 150 * m])]
        let drive = { (carry: Double) in
            Scorecard.HoleShot(shotNumber: 1, club: "Driver", measurement: .init(ballSpeed: 65, carry: carry * m, carrySide: 20 * m))
        }
        let holes = [
            Scorecard.Hole(holeNumber: 1, par: 4, grossScore: 5, shots: [drive(230)]),
            Scorecard.Hole(holeNumber: 2, par: 5, grossScore: 5, shots: [drive(240)]),
            Scorecard.Hole(holeNumber: 3, par: 3, grossScore: 3, shots: [drive(200)]),
            Scorecard.Hole(holeNumber: 4, par: 4, grossScore: 4,
                           shots: [Scorecard.HoleShot(shotNumber: 1, club: "3Wood", measurement: .init(carry: 210 * m))]),
        ]
        let result = PracticeVsCourse.drive(practice: practice, course: holes)
        XCTAssertEqual(result.practice?.shots, 3)
        XCTAssertEqual(result.course?.shots, 2)
        XCTAssertEqual(result.practice!.carry!, 260, accuracy: 0.01)
        XCTAssertEqual(result.course!.carry!, 235, accuracy: 0.01)
        XCTAssertEqual(result.carryChange!, -25, accuracy: 0.01)
        XCTAssertEqual(result.course?.missShare, 1)
    }

    func testMonthlyLink() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        func month(_ n: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: n, day: 1))! }
        let swings = (1...5).map { MonthSwings(month: month($0), swings: $0 * 100, practiceDays: $0) }
        // More practice, lower scores; one 9-hole round is scaled to 18.
        let rounds = [
            ScoredRound(date: month(1).addingTimeInterval(86_400), holes: 18, toPar: 30),
            ScoredRound(date: month(2).addingTimeInterval(86_400), holes: 9, toPar: 13),
            ScoredRound(date: month(3).addingTimeInterval(86_400), holes: 18, toPar: 22),
            ScoredRound(date: month(5).addingTimeInterval(86_400), holes: 18, toPar: 18),
        ]
        let hcps: [(date: Date, value: Double)] = (0...5).map { (month(1).addingTimeInterval(Double($0) * 31 * 86_400 - 86_400), 20 - Double($0)) }
        let link = PracticeVsCourse.link(swings: swings, rounds: rounds, handicaps: hcps, calendar: calendar)
        XCTAssertEqual(link.months.count, 5)
        XCTAssertEqual(link.months[1].toParPer18!, 26, accuracy: 0.01)
        XCTAssertNil(link.months[3].toParPer18)
        XCTAssertEqual(link.scoringMonths, 4)
        XCTAssertLessThan(link.scoringCorrelation!, -0.9)
        XCTAssertNotNil(link.busyVersusQuiet)
    }
}
