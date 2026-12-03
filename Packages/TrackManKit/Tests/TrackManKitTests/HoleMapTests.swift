import XCTest
@testable import TrackManKit

final class HoleMapTests: XCTestCase {
    private let m = 1 / Units.yardsPerMeter // meters per yard

    private func shot(_ n: Int, from: String, to: String, total: Double? = nil, side: Double? = nil, left: Double?) -> Scorecard.HoleShot {
        Scorecard.HoleShot(shotNumber: n, club: "Driver", launchLie: from, finalLie: to,
                           measurement: .init(total: total.map { $0 * m }, carrySide: side.map { $0 * m },
                                              distanceFromPin: left.map { $0 * m }))
    }

    func testNoShotsOrLengthGivesNoMap() {
        XCTAssertNil(HoleMap.layout(for: Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 4)))
        XCTAssertNil(HoleMap.layout(for: Scorecard.Hole(holeNumber: 1, par: 4, grossScore: 4,
                                                        shots: [shot(1, from: "Tee", to: "Fairway", left: 150)])))
    }

    /// A 400 yard par 4: drive 250 with 20 right, leaving 150; approach to the
    /// green; putts entered as a count.
    func testDriveDriftsRightAndMatchesPinDistance() throws {
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 4, putts: 2,
                                  shots: [shot(1, from: "Tee", to: "Rough", total: 250, side: 20, left: 150),
                                          shot(2, from: "Rough", to: "Green", total: 148, side: -3, left: 8)])
        let map = try XCTUnwrap(HoleMap.layout(for: hole))
        XCTAssertEqual(map.lengthYards, 400, accuracy: 0.01)
        XCTAssertEqual(map.shots.count, 2)

        let drive = map.shots[0]
        XCTAssertEqual(drive.start, HolePoint(x: 0, y: 0))
        XCTAssertGreaterThan(drive.end.x, 15, "finishes right of the line")
        XCTAssertEqual(drive.end.distance(to: map.pin), 150, accuracy: 0.01)
        XCTAssertEqual(drive.endLie, .rough)

        let approach = map.shots[1]
        XCTAssertEqual(approach.start, drive.end)
        XCTAssertEqual(approach.startLie, .rough)
        XCTAssertEqual(approach.end.distance(to: map.pin), 8, accuracy: 0.01)
        XCTAssertEqual(map.untrackedPutts, 2)
        XCTAssertGreaterThanOrEqual(map.maxLateralYards, drive.end.x)
    }

    func testHoledShotEndsAtPin() throws {
        let hole = Scorecard.Hole(holeNumber: 3, par: 3, distance: 150 * m, grossScore: 2,
                                  shots: [shot(1, from: "Tee", to: "Green", total: 145, side: 2, left: 5),
                                          shot(2, from: "Green", to: "Hole", left: 0)])
        let map = try XCTUnwrap(HoleMap.layout(for: hole))
        XCTAssertEqual(map.shots.last?.end, map.pin)
        XCTAssertEqual(map.shots.last?.holed, true)
        XCTAssertEqual(map.shots.last?.isPutt, true)
        XCTAssertEqual(map.untrackedPutts, 0)
    }

    /// When the first shot's pin distance is the whole hole, each value is
    /// where the shot started.
    func testPinDistancesReportedFromStart() throws {
        let hole = Scorecard.Hole(holeNumber: 2, par: 4, distance: 380 * m, grossScore: 3,
                                  shots: [shot(1, from: "Tee", to: "Fairway", total: 260, left: 380),
                                          shot(2, from: "Fairway", to: "Green", total: 115, left: 120),
                                          shot(3, from: "Green", to: "Green", left: 6)])
        let map = try XCTUnwrap(HoleMap.layout(for: hole))
        XCTAssertEqual(map.shots[0].end.distance(to: map.pin), 120, accuracy: 0.01)
        XCTAssertEqual(map.shots[1].end.distance(to: map.pin), 6, accuracy: 0.01)
        XCTAssertEqual(map.shots[2].end, map.pin, "last shot holed: score equals shots")
    }

    func testOnlyPinDistanceGoesStraightAtThePin() {
        let end = HoleMap.finish(from: HolePoint(x: 0, y: 0), pin: HolePoint(x: 0, y: 300), travelled: nil, side: nil, toPin: 100)
        XCTAssertEqual(end.x, 0, accuracy: 0.001)
        XCTAssertEqual(end.y, 200, accuracy: 0.001)
    }

    func testDistanceAndSideWithoutPinDistance() {
        let end = HoleMap.finish(from: HolePoint(x: 0, y: 0), pin: HolePoint(x: 0, y: 300), travelled: 100, side: -10, toPin: nil)
        XCTAssertEqual(end.x, -10, accuracy: 0.001)
        XCTAssertEqual(end.y, (100.0 * 100 - 100).squareRoot(), accuracy: 0.001)
    }
}
