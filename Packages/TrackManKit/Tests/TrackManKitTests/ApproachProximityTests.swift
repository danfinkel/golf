import XCTest
@testable import TrackManKit

final class ApproachProximityTests: XCTestCase {
    private let m = 1 / Units.yardsPerMeter // meters per yard

    private func shot(_ n: Int, from: String, to: String, leftYards: Double) -> Scorecard.HoleShot {
        Scorecard.HoleShot(shotNumber: n, club: nil, launchLie: from, finalLie: to,
                           measurement: .init(distanceFromPin: leftYards * m))
    }

    /// A par 4: drive to `approachYards`, approach to `feetLeft`, putts entered.
    private func parFour(approachYards: Double, feetLeft: Double, finalLie: String = "Green") -> Scorecard.Hole {
        Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 4, putts: 2,
                       shots: [shot(1, from: "Tee", to: "Fairway", leftYards: approachYards),
                               shot(2, from: "Fairway", to: finalLie, leftYards: feetLeft / 3)])
    }

    func testBucketsFiftyToTwoHundred() {
        let report = ApproachProximity.analyze([])
        XCTAssertEqual(report.buckets.map(\.label), ["50–75", "75–100", "100–125", "125–150", "150–175", "175–200"])
        XCTAssertEqual(report.shots, 0)
        XCTAssertNil(report.averageFeet)
    }

    func testAveragesFeetLeftByStartingDistance() {
        let rounds = [[parFour(approachYards: 140, feetLeft: 20), parFour(approachYards: 130, feetLeft: 30)],
                      [parFour(approachYards: 160, feetLeft: 36)]]
        let report = ApproachProximity.analyze(rounds)
        XCTAssertEqual(report.bucket(from: 125)?.shots, 2)
        XCTAssertEqual(report.bucket(from: 125)?.averageFeet ?? 0, 25, accuracy: 0.01)
        XCTAssertEqual(report.bucket(from: 150)?.averageFeet ?? 0, 36, accuracy: 0.01)
        XCTAssertEqual(report.bucket(from: 150)?.greens, 1)
        XCTAssertNil(report.bucket(from: 50)?.averageFeet)
        XCTAssertEqual(report.averageFeet ?? 0, (20 + 30 + 36) / 3, accuracy: 0.01)
    }

    func testMissedGreensCountButNotAsGreens() {
        // Approach from 110 to rough 15 yards short, chip and two putts.
        let hole = Scorecard.Hole(holeNumber: 3, par: 4, distance: 380 * m, grossScore: 5, putts: 2,
                                  shots: [shot(1, from: "Tee", to: "Fairway", leftYards: 110),
                                          shot(2, from: "Fairway", to: "Rough", leftYards: 15),
                                          shot(3, from: "Rough", to: "Green", leftYards: 2)])
        let bucket = ApproachProximity.analyze([[hole]]).bucket(from: 100)
        XCTAssertEqual(bucket?.shots, 1)
        XCTAssertEqual(bucket?.averageFeet ?? 0, 45, accuracy: 0.01)
        XCTAssertEqual(bucket?.greens, 0)
    }

    func testParThreeTeeShotsCountAndLongShotsDoNot() {
        let parThree = Scorecard.Hole(holeNumber: 4, par: 3, distance: 165 * m, grossScore: 3, putts: 2,
                                      shots: [shot(1, from: "Tee", to: "Green", leftYards: 4)])
        let long = parFour(approachYards: 220, feetLeft: 50)
        let report = ApproachProximity.analyze([[parThree, long]])
        XCTAssertEqual(report.shots, 1)
        XCTAssertEqual(report.bucket(from: 150)?.averageFeet ?? 0, 12, accuracy: 0.01)
    }
}
