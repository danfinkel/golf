import XCTest
@testable import TrackManKit

final class PersonalRecordsTests: XCTestCase {
    private typealias Round = PersonalRecords.Round
    private typealias Shot = PersonalRecords.Shot

    private func day(_ n: Int) -> Date { Date(timeIntervalSince1970: Double(n) * 86_400) }
    private func meters(_ yards: Double) -> Double { yards / Units.yardsPerMeter }
    private func mps(_ mph: Double) -> Double { mph / Units.mphPerMetersPerSecond }

    private func shot(_ id: String, session: String = "s", day n: Int, club: String = "Driver",
                      clubSpeed: Double? = nil, ballSpeed: Double? = nil, total: Double? = nil) -> Shot {
        Shot(source: .practiceShot(id: id, sessionID: session), date: day(n), club: club,
             clubSpeed: clubSpeed.map(mps), ballSpeed: ballSpeed.map(mps), total: total.map(meters))
    }

    func testBestRoundsKeepNineAndEighteenApart() {
        let records = PersonalRecords(rounds: [
            Round(id: "c", date: day(3), holesPlayed: 18, grossScore: 84, putts: 31, greens: 7),
            Round(id: "a", date: day(1), holesPlayed: 18, grossScore: 88, putts: 33, greens: 9),
            Round(id: "b", date: day(2), holesPlayed: 9, grossScore: 41, putts: 15, greens: 3),
            Round(id: "d", date: day(4), holesPlayed: 12, grossScore: 30, birdies: 2),
        ], shots: [], handicaps: [])
        XCTAssertEqual(records[.best18]?.value, 84)
        XCTAssertEqual(records[.best18]?.previous, 88)
        XCTAssertEqual(records[.best18]?.source, .round(id: "c"))
        XCTAssertEqual(records[.best9]?.value, 41)
        XCTAssertNil(records[.best9]?.previous)
        XCTAssertEqual(records[.fewestPutts18]?.value, 31)
        XCTAssertEqual(records[.mostGreens18]?.source, .round(id: "a"))
        XCTAssertEqual(records[.mostBirdies]?.source, .round(id: "d"))
    }

    func testMatchingARecordDoesNotTakeIt() {
        let records = PersonalRecords(rounds: [
            Round(id: "a", date: day(1), holesPlayed: 9, grossScore: 40, longestDrive: meters(250.4)),
            // Shows as the same 250 yards.
            Round(id: "b", date: day(2), holesPlayed: 9, grossScore: 40, longestDrive: meters(249.6)),
        ], shots: [], handicaps: [])
        XCTAssertEqual(records[.best9]?.source, .round(id: "a"))
        XCTAssertNil(records[.best9]?.previous)
        XCTAssertEqual(records[.longestDrive]?.value, 250)
        XCTAssertEqual(records[.longestDrive]?.source, .round(id: "a"))
    }

    func testMissingAndZeroValuesSetNoRecords() {
        let records = PersonalRecords(rounds: [
            Round(id: "a", date: day(1), holesPlayed: 9, grossScore: 0, birdies: 0, putts: 0, greens: 0, longestDrive: 0, topBallSpeed: .nan),
        ], shots: [shot("1", day: 1, clubSpeed: 0)], handicaps: [])
        XCTAssertTrue(records.all.isEmpty)
        XCTAssertTrue(records.highlights.isEmpty)
    }

    func testShotRecordsNameTheShotAndIgnoreMisreads() {
        let records = PersonalRecords(rounds: [Round(id: "r", date: day(3), holesPlayed: 9, topBallSpeed: mps(150))], shots: [
            shot("1", day: 1, clubSpeed: 98, ballSpeed: 142, total: 240),
            shot("2", day: 2, clubSpeed: 101, ballSpeed: 146, total: 238),
            // Ball speed twice what the club could give, then a club speed misread.
            shot("3", day: 3, clubSpeed: 95, ballSpeed: 190, total: 400),
            shot("4", day: 4, clubSpeed: 140, ballSpeed: 90),
            shot("5", day: 5, club: "7Iron", total: 300),
            Shot(source: .round(id: "r"), date: day(6), club: "3Wood", clubSpeed: mps(103), ballSpeed: mps(140), total: meters(260)),
        ], handicaps: [])
        XCTAssertEqual(records[.clubSpeed]?.value, 103)
        XCTAssertEqual(records[.clubSpeed]?.club, "3Wood")
        XCTAssertEqual(records[.clubSpeed]?.previous, 101)
        XCTAssertEqual(records[.ballSpeed]?.value, 150)
        XCTAssertEqual(records[.ballSpeed]?.source, .round(id: "r"))
        XCTAssertEqual(records[.longestPracticeDrive]?.value, 240)
        XCTAssertEqual(records[.longestPracticeDrive]?.source, .practiceShot(id: "1", sessionID: "s"))
        XCTAssertNil(records[.longestDrive], "Practice drives aren't course drives")
    }

    func testPreviousIsTheBestBeforeTheSession() {
        let first = PersonalRecords(rounds: [], shots: [
            shot("1", day: 1, clubSpeed: 95), shot("2", day: 1, clubSpeed: 97),
        ], handicaps: [])
        XCTAssertNil(first[.clubSpeed]?.previous, "A first session beats nothing")
        let second = PersonalRecords(rounds: [], shots: [
            shot("1", day: 1, clubSpeed: 97),
            shot("2", session: "t", day: 2, clubSpeed: 99), shot("3", session: "t", day: 2, clubSpeed: 102),
        ], handicaps: [])
        XCTAssertEqual(second[.clubSpeed]?.value, 102)
        XCTAssertEqual(second[.clubSpeed]?.previous, 97)
    }

    func testLowestHandicapCanBeBetterThanScratch() {
        let records = PersonalRecords(rounds: [], shots: [], handicaps: [(day(1), 1.2), (day(3), 0.4), (day(2), -0.3)])
        XCTAssertEqual(records[.lowestHandicap]?.value, -0.3)
        XCTAssertEqual(records[.lowestHandicap]?.previous, 1.2)
        XCTAssertEqual(records[.lowestHandicap]?.date, day(2))
    }

    func testNewMeansRecentlyBroken() {
        let records = PersonalRecords(rounds: [
            Round(id: "a", date: day(1), holesPlayed: 9, grossScore: 45, putts: 14),
            Round(id: "b", date: day(100), holesPlayed: 9, grossScore: 41, putts: 16, longestDrive: meters(230)),
        ], shots: [], handicaps: [])
        XCTAssertEqual(records[.best9]?.isNew(now: day(110)), true)
        XCTAssertEqual(records[.best9]?.isNew(now: day(120)), false)
        XCTAssertEqual(records[.fewestPutts9]?.isNew(now: day(110)), false)
        XCTAssertEqual(records[.longestDrive]?.isNew(now: day(110)), false, "A first isn't a broken record")
    }

    func testHighlightsFillInForMissingRecords() {
        let full = PersonalRecords(rounds: [
            Round(id: "a", date: day(1), holesPlayed: 18, grossScore: 80, birdies: 1, longestDrive: meters(250)),
            Round(id: "b", date: day(2), holesPlayed: 9, grossScore: 38),
        ], shots: [shot("1", day: 1, clubSpeed: 100, total: 245)], handicaps: [(day(1), 9)])
        XCTAssertEqual(full.highlights.map(\.kind), [.best18, .longestDrive, .clubSpeed])
        let nines = PersonalRecords(rounds: [Round(id: "a", date: day(1), holesPlayed: 9, grossScore: 40, birdies: 1)],
                                    shots: [], handicaps: [(day(1), 9)])
        XCTAssertEqual(nines.highlights.map(\.kind), [.best9, .lowestHandicap, .mostBirdies])
    }
}
