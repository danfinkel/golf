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

    private func tracked(_ n: Int, club: String? = nil, from: String?, to: String?, pin: Double?, total: Double?) -> Scorecard.HoleShot {
        Scorecard.HoleShot(shotNumber: n, club: club, launchLie: from, finalLie: to,
                           measurement: .init(total: total.map { $0 * m }, distanceFromPin: pin.map { $0 * m }))
    }

    func testEnumStyleLieNames() {
        XCTAssertEqual(Lie(trackMan: "LIGHT_ROUGH"), .rough)
        XCTAssertEqual(Lie(trackMan: "FIRST_CUT"), .rough)
        XCTAssertEqual(Lie(trackMan: "FAIRWAY"), .fairway)
        XCTAssertEqual(Lie(trackMan: "GREEN_FRINGE"), .fringe)
        XCTAssertEqual(Lie(trackMan: "OUT_OF_BOUNDS"), .penalty)
        XCTAssertTrue(Lie.isHoled("IN_HOLE"))
    }

    /// Every stroke tracked, distanceFromPin given where each shot started,
    /// and a tee 20% off the scorecard length: the travel distances show
    /// which reading is right, and the last stroke is holed by the score.
    func testStartConventionFoundFromTravel() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 4, putts: 2,
                                  shots: [tracked(1, from: "Tee", to: "Fairway", pin: 330, total: 200),
                                          tracked(2, from: "Fairway", to: "Green", pin: 130, total: 125),
                                          tracked(3, from: "Green", to: "Green", pin: 5, total: 4.5),
                                          tracked(4, from: "Green", to: "Green", pin: 0.5, total: 0.5)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 1, "\(report.skipped)")
        let shots = Dictionary(uniqueKeysWithValues: report.categories.map { ($0.category, $0.shots) })
        XCTAssertEqual(shots[.putting], 2)
        XCTAssertEqual(shots[.driving], 1)
        XCTAssertEqual(shots[.approach], 1)
    }

    func testPinDistanceReadingsChosenByFit() {
        // Finish convention: 400 -> 150 (250 travelled) -> 10 (140 travelled).
        let finish = [tracked(1, from: nil, to: nil, pin: 150, total: 250), tracked(2, from: nil, to: nil, pin: 10, total: 140),
                      tracked(3, from: nil, to: nil, pin: 0, total: 10)]
        XCTAssertEqual(PinDistances.finishes(finish, holeMeters: 400 * m).map { $0.map { ($0 / m).rounded() } }, [150, 10, 0])
        // Start convention for the same hole.
        let start = [tracked(1, from: nil, to: nil, pin: 400, total: 250), tracked(2, from: nil, to: nil, pin: 150, total: 140),
                     tracked(3, from: nil, to: nil, pin: 10, total: 10)]
        XCTAssertEqual(PinDistances.finishes(start, holeMeters: 400 * m).map { $0.map { ($0 / m).rounded() } }, [150, 10, nil])
    }

    /// No lies at all: a putter means the green, and the hole is still read.
    func testPutterStandsInForMissingLies() {
        let hole = Scorecard.Hole(holeNumber: 5, par: 3, distance: 160 * m, grossScore: 3,
                                  shots: [tracked(1, club: "7Iron", from: nil, to: nil, pin: 8, total: 155),
                                          tracked(2, club: "Putter", from: nil, to: nil, pin: 1, total: 7),
                                          tracked(3, club: "Putter", from: nil, to: nil, pin: 0, total: 1)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 1, "\(report.skipped)")
        XCTAssertEqual(report.categories.first { $0.category == .putting }?.shots, 2)
    }

    /// A hole that can't be followed says why.
    func testSkipReasonIsReported() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 5,
                                  shots: [tracked(1, from: "Tee", to: "Moon", pin: nil, total: nil),
                                          tracked(2, from: "Moon", to: "Green", pin: 5, total: nil)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 0)
        XCTAssertEqual(report.skipped.first?.reason, .missingDistance)
        XCTAssertEqual(report.unknownLies, ["Moon"])
    }
}
