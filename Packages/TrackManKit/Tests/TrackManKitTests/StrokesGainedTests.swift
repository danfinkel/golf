import XCTest
@testable import TrackManKit

final class StrokesGainedTests: XCTestCase {
    private let m = 1 / Units.yardsPerMeter // meters per yard

    private func shot(_ n: Int, from: String, to: String, leftYards: Double) -> Scorecard.HoleShot {
        Scorecard.HoleShot(shotNumber: n, club: nil, launchLie: from, finalLie: to,
                           measurement: .init(distanceFromPin: leftYards * m))
    }

    func testLieNames() {
        XCTAssertEqual(Lie(trackMan: "Tee"), .tee)
        XCTAssertEqual(Lie(trackMan: "Fairway"), .fairway)
        XCTAssertEqual(Lie(trackMan: "Green"), .green)
        XCTAssertEqual(Lie(trackMan: "GreenFringe"), .fringe)
        XCTAssertEqual(Lie(trackMan: "Bunker"), .sand)
        XCTAssertEqual(Lie(trackMan: "Rough"), .rough)
        XCTAssertEqual(Lie(trackMan: "Water"), .penalty)
        XCTAssertNil(Lie(trackMan: ""))
    }

    func testBaselineInterpolates() {
        XCTAssertEqual(StrokesBaseline.expected(.tee, yards: 400), 3.99, accuracy: 0.001)
        XCTAssertEqual(StrokesBaseline.expected(.fairway, yards: 150), 2.945, accuracy: 0.001)
        XCTAssertEqual(StrokesBaseline.expected(.green, yards: 10.0 / 3), 1.61, accuracy: 0.001)
    }

    /// A par 4 of 400 yards: drive to 150 fairway, approach to 20 ft, two putts.
    func testParFourWithEnteredPutts() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 4, putts: 2,
                                  greenInRegulation: true,
                                  shots: [shot(1, from: "Tee", to: "Fairway", leftYards: 150),
                                          shot(2, from: "Fairway", to: "Green", leftYards: 20.0 / 3)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 1)
        let gains = Dictionary(uniqueKeysWithValues: report.categories.map { ($0.category, $0.strokes) })
        XCTAssertEqual(gains[.driving]!, 3.99 - 2.945 - 1, accuracy: 0.001)
        XCTAssertEqual(gains[.approach]!, 2.945 - 1.87 - 1, accuracy: 0.001)
        XCTAssertEqual(gains[.putting]!, 1.87 - 2, accuracy: 0.001)
        XCTAssertEqual(report.otherPer18, 0, accuracy: 0.001)
        XCTAssertEqual(report.putting.first?.label, "20–40 ft")
        // The approach starts exactly 150 yd out, the lower edge of the 150–200 band.
        XCTAssertEqual(report.proximity.first?.label, "150–200 yd")
    }

    /// Putts tracked as shots, ending in the cup, plus a chip from 30 yards.
    func testTrackedPuttsAndShortGame() {
        let hole = Scorecard.Hole(holeNumber: 2, par: 4, distance: 380 * m, grossScore: 5, putts: 2,
                                  greenInRegulation: false,
                                  shots: [shot(1, from: "Tee", to: "Rough", leftYards: 170),
                                          shot(2, from: "Rough", to: "Rough", leftYards: 30),
                                          shot(3, from: "Rough", to: "Green", leftYards: 2),
                                          shot(4, from: "Green", to: "Green", leftYards: 0.3),
                                          shot(5, from: "Green", to: "Hole", leftYards: 0)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 1)
        let shots = Dictionary(uniqueKeysWithValues: report.categories.map { ($0.category, $0.shots) })
        XCTAssertEqual(shots[.driving], 1)
        XCTAssertEqual(shots[.approach], 1)
        XCTAssertEqual(shots[.shortGame], 1)
        XCTAssertEqual(shots[.putting], 2)
        XCTAssertEqual(report.otherPer18 / 18, 0, accuracy: 0.001)
        XCTAssertEqual(report.scrambleChances, 1)
        XCTAssertEqual(report.scrambles, 0)
    }

    func testStartingDistanceConvention() {
        // distanceFromPin given as the start of each shot: 400, 150, then putts entered.
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 4, putts: 2,
                                  shots: [shot(1, from: "Tee", to: "Fairway", leftYards: 400),
                                          shot(2, from: "Fairway", to: "Green", leftYards: 150)])
        let steps = StrokesGained.steps(for: hole)
        // The finish of the last shot is unknown, so the hole can't be scored.
        XCTAssertNil(steps)
    }

    func testSkipsHolesWithoutShots() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 3, distance: 150 * m, grossScore: 3, putts: 3, greenInRegulation: true)
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 0)
        XCTAssertEqual(report.threePutts, 1)
        XCTAssertEqual(report.parTypes.first?.averageToPar, 0)
    }

    /// Putts tracked until a conceded (gimme) putt: the score holds the last stroke.
    func testGimmeAfterTrackedPutt() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 4, putts: 2,
                                  greenInRegulation: true,
                                  shots: [shot(1, from: "Tee", to: "Fairway", leftYards: 150),
                                          shot(2, from: "Fairway", to: "Green", leftYards: 20.0 / 3),
                                          shot(3, from: "Green", to: "Green", leftYards: 2.0 / 3)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 1)
        let gains = Dictionary(uniqueKeysWithValues: report.categories.map { ($0.category, $0.strokes) })
        XCTAssertEqual(gains[.putting]!, 1.87 - 2, accuracy: 0.001)
        XCTAssertEqual(report.otherPer18, 0, accuracy: 0.001)
        XCTAssertEqual(report.putting.first?.label, "20–40 ft")
    }

    /// A shot with no final lie takes the next shot's launch lie.
    func testMissingFinalLieUsesNextLaunchLie() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 4, putts: 2,
                                  shots: [shot(1, from: "Tee", to: "", leftYards: 150),
                                          shot(2, from: "Fairway", to: "Green", leftYards: 20.0 / 3)])
        XCTAssertEqual(StrokesGained.analyze([[hole]]).holes, 1)
    }

    /// Water off the tee: the penalty stroke is charged to the drive and the
    /// hole still adds up.
    func testPenaltyStrokeAddsUp() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 4,
                                  shots: [shot(1, from: "Tee", to: "Water", leftYards: 200),
                                          shot(2, from: "Rough", to: "Green", leftYards: 20.0 / 3),
                                          shot(3, from: "Green", to: "Hole", leftYards: 0)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 1)
        let gains = Dictionary(uniqueKeysWithValues: report.categories.map { ($0.category, $0.strokes) })
        XCTAssertEqual(gains[.driving]!, 3.99 - (3.42 + 1) - 1, accuracy: 0.001)
        XCTAssertEqual(report.otherPer18, 0, accuracy: 0.001)
    }

    /// A holed-out list that is shorter than the score is missing shots; it
    /// is left out instead of turning the gap into "penalties".
    func testSkipsHolesWithMissingShots() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 6,
                                  shots: [shot(1, from: "Tee", to: "Fairway", leftYards: 150),
                                          shot(2, from: "Fairway", to: "Green", leftYards: 20.0 / 3),
                                          shot(3, from: "Green", to: "Hole", leftYards: 0)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 0)
        XCTAssertEqual(report.holesWithShots, 1)
    }
}
