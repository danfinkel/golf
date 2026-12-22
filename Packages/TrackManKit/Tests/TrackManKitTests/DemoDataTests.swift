import XCTest
@testable import TrackManKit

final class DemoDataTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_797_000_000) // Dec 2026
    private lazy var demo = DemoData(now: now)

    func testSameSeedGivesSameData() {
        let again = DemoData(now: now)
        XCTAssertEqual(demo.scorecards, again.scorecards)
        XCTAssertEqual(demo.activities, again.activities)
        XCTAssertEqual(demo.handicapHistory, again.handicapHistory)
    }

    func testCoversRecentMonthsAndNothingInTheFuture() throws {
        XCTAssertGreaterThanOrEqual(demo.scorecards.count, 12)
        XCTAssertGreaterThanOrEqual(demo.activities.count, 30)
        let dates = demo.scorecards.compactMap(\.date) + demo.activities.compactMap(\.date)
        XCTAssertEqual(dates.count, demo.scorecards.count + demo.activities.count, "every item has a date")
        for date in dates {
            XCTAssertLessThan(date, now)
            XCTAssertGreaterThan(date, now.addingTimeInterval(-125 * 24 * 3600))
        }
        // Something in the last week and something over three months ago,
        // so the 1M and 6M filters differ.
        XCTAssertTrue(dates.contains { now.timeIntervalSince($0) < 7 * 24 * 3600 })
        XCTAssertTrue(dates.contains { now.timeIntervalSince($0) > 95 * 24 * 3600 })
        // Newest first, as TrackMan returns them.
        let roundDates = demo.scorecards.compactMap(\.date)
        XCTAssertEqual(roundDates, roundDates.sorted(by: >))
    }

    func testIdsCannotCollideWithTrackMan() {
        let ids = demo.scorecards.map(\.id) + demo.activities.map(\.id) + demo.handicapHistory.map(\.id)
        XCTAssertTrue(ids.allSatisfy { $0.hasPrefix(DemoData.idPrefix) })
        XCTAssertEqual(Set(ids).count, ids.count)
    }

    func testSessionsCarryTheirShots() throws {
        for activity in demo.activities {
            let shots = try XCTUnwrap(demo.strokes[activity.id])
            XCTAssertEqual(shots.count, activity.strokeCount)
            XCTAssertTrue(Metrics.isFullSwing(typename: activity.typename, kind: activity.kind))
            for shot in shots {
                XCTAssertTrue(DrillLibrary.clubs.contains(shot.club ?? ""), "\(shot.club ?? "nil") is a TrackMan club id")
                let m = try XCTUnwrap(shot.measurement)
                XCTAssertNotNil(m.carry)
                XCTAssertNotNil(m.clubSpeed)
                XCTAssertNotNil(m.impactOffset)
            }
        }
    }

    func testDriverAndSevenIronCarryLikeAMidHandicapper() throws {
        let shots = demo.strokes.values.flatMap { $0 }
        func medianCarryYards(_ club: String) -> Double {
            let carries = shots.filter { $0.club == club }.compactMap { $0.measurement?.carry }.sorted()
            return carries[carries.count / 2] * Units.yardsPerMeter
        }
        XCTAssertEqual(medianCarryYards("Driver"), 228, accuracy: 15)
        XCTAssertEqual(medianCarryYards("7Iron"), 153, accuracy: 12)
    }

    func testRoundsAreConsistentAndPlausible() throws {
        var grossScores: [Int] = []
        for card in demo.scorecards {
            let holes = try XCTUnwrap(card.holes)
            XCTAssertEqual(holes.count, 18)
            let gross = try XCTUnwrap(card.grossScore)
            XCTAssertEqual(holes.compactMap(\.grossScore).reduce(0, +), gross)
            XCTAssertEqual(card.outScore! + card.inScore!, gross)
            XCTAssertEqual(holes.compactMap(\.putts).reduce(0, +), card.stat?.numberOfPutts)
            XCTAssertEqual(holes.filter { $0.greenInRegulation == true }.count, card.stat?.greenInRegulation)
            XCTAssertEqual(card.toPar, gross - 72)
            XCTAssertTrue(RoundMetrics.isFinished(isCompleted: card.isCompleted ?? false, holesPlayed: card.numberOfHolesPlayed))
            grossScores.append(gross)
        }
        let average = Double(grossScores.reduce(0, +)) / Double(grossScores.count)
        XCTAssertGreaterThan(average, 76)
        XCTAssertLessThan(average, 92)
    }

    func testStrokesGainedFollowsTheHoles() {
        let report = StrokesGained.analyze(demo.scorecards.map { $0.holes ?? [] })
        XCTAssertEqual(report.unknownLies, [])
        XCTAssertEqual(report.holesWithShots, demo.scorecards.count * 18)
        // Nearly every hole can be followed tee to cup.
        XCTAssertGreaterThan(Double(report.holes), 0.95 * Double(report.holesWithShots))
        XCTAssertLessThan(report.totalPer18, 0, "a mid-handicapper loses strokes to a tour pro")
        XCTAssertTrue(report.categories.allSatisfy { $0.shots > 0 })
    }

    func testTheBestEightOfTheLatestTwentyRoundsAreInTheAverage() {
        let recent = demo.handicapHistory.prefix(20)
        let used = recent.filter { $0.isInAvg == true }.compactMap(\.scoreDifferential)
        let unused = recent.filter { $0.isInAvg == false }.compactMap(\.scoreDifferential)
        XCTAssertEqual(used.count, 8)
        XCTAssertFalse(unused.isEmpty)
        XCTAssertLessThanOrEqual(used.max() ?? .infinity, unused.min() ?? -.infinity)
        XCTAssertTrue(demo.handicapHistory.dropFirst(20).allSatisfy { $0.isInAvg == false })
    }

    func testHandicapHistoryEndsAtTheCurrentHandicap() throws {
        let latest = try XCTUnwrap(demo.handicapHistory.first)
        XCTAssertEqual(latest.hcpNew, demo.currentHandicap)
        XCTAssertEqual(demo.handicapHistory.count, demo.scorecards.count)
        let oldest = try XCTUnwrap(demo.handicapHistory.last?.hcpNew)
        XCTAssertLessThan(demo.currentHandicap, oldest + 1, "the sample golfer isn't getting worse")
    }
}
