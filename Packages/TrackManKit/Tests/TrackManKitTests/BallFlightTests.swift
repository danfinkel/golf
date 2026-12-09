import XCTest
@testable import TrackManKit

final class BallFlightTests: XCTestCase {
    /// A typical driver: 160 mph ball speed, 12° launch, 2,600 rpm.
    private let drive = BallFlightInput(ballSpeed: 71.5, launchAngle: 12, launchDirection: 1, spinRate: 2_600,
                                        spinAxis: 3, carry: 228, carrySide: 9, maxHeight: 29, total: 252, totalSide: 11)

    func testRawSimulationIsInTheRightBallpark() {
        let raw = BallFlight.simulate(speed: 71.5, launch: 12, direction: 0, spinRPM: 2_600, axis: 0)
        let carryYards = Units.yards(fromMeters: raw.last!.x)
        XCTAssertEqual(carryYards, 245, accuracy: 25)
        XCTAssertEqual(raw.last!.z, 0, accuracy: 1e-9)
        XCTAssertEqual(raw.last!.y, 0, accuracy: 1e-6)
    }

    func testPositiveSpinAxisCurvesRight() {
        let fade = BallFlight.simulate(speed: 60, launch: 14, direction: 0, spinRPM: 4_000, axis: 10)
        let draw = BallFlight.simulate(speed: 60, launch: 14, direction: 0, spinRPM: 4_000, axis: -10)
        XCTAssertGreaterThan(fade.last!.y, 3)
        XCTAssertLessThan(draw.last!.y, -3)
    }

    func testPathLandsOnTheMeasuredNumbers() throws {
        let path = try XCTUnwrap(BallFlight.path(for: drive))
        XCTAssertEqual(path.landing.x, 228, accuracy: 1e-6)
        XCTAssertEqual(path.landing.y, 9, accuracy: 1e-6)
        XCTAssertEqual(path.apex.z, 29, accuracy: 0.5)
        XCTAssertEqual(path.finish.x, 252, accuracy: 1e-6)
        XCTAssertEqual(path.finish.y, 11, accuracy: 1e-6)
        XCTAssertTrue(path.hasRoll)
        XCTAssertEqual(path.points.first, FlightPoint(time: 0, x: 0, y: 0, z: 0))
    }

    func testTimesIncreaseAndPositionInterpolates() throws {
        let path = try XCTUnwrap(BallFlight.path(for: drive))
        for (a, b) in zip(path.points, path.points.dropFirst()) {
            XCTAssertLessThan(a.time, b.time)
        }
        XCTAssertEqual(path.position(at: -1), path.points.first)
        XCTAssertEqual(path.position(at: path.duration + 5), path.finish)
        let mid = path.position(at: path.landing.time / 2)
        XCTAssertGreaterThan(mid.z, 10)
        XCTAssertEqual(path.trail(until: 1).last, path.position(at: 1))
    }

    func testCurveShapesTheShotWithoutSpinAxis() throws {
        // On-course shots have curve and side but no spin axis.
        let input = BallFlightInput(ballSpeed: 55, launchAngle: 16, spinRate: 6_000, carry: 150, carrySide: -6, curve: -10)
        let path = try XCTUnwrap(BallFlight.path(for: input))
        XCTAssertEqual(path.landing.y, -6, accuracy: 1e-6)
        // Starts right of the line (launch line ends at +4) before drawing back left.
        let early = path.points.first { $0.x > 40 }!
        XCTAssertGreaterThan(early.y, 0)
        XCTAssertFalse(path.hasRoll)
    }

    func testCarryAloneStillFlies() throws {
        let path = try XCTUnwrap(BallFlight.path(for: BallFlightInput(carry: 140)))
        XCTAssertEqual(path.landing.x, 140, accuracy: 1e-6)
        XCTAssertGreaterThan(path.apex.z, 5)
    }

    func testNothingToFly() {
        XCTAssertNil(BallFlight.path(for: BallFlightInput()))
        XCTAssertNil(BallFlight.path(for: BallFlightInput(ballSpeed: 3, carry: 0.2)))
    }
}

final class ClubFaceTests: XCTestCase {
    func testKindsFromTrackManNames() {
        XCTAssertEqual(ClubFaceKind(club: "Driver"), .driver)
        XCTAssertEqual(ClubFaceKind(club: "3Wood"), .wood)
        XCTAssertEqual(ClubFaceKind(club: "4Hybrid"), .hybrid)
        XCTAssertEqual(ClubFaceKind(club: "7Iron"), .iron)
        XCTAssertEqual(ClubFaceKind(club: "PitchingWedge"), .wedge)
        XCTAssertEqual(ClubFaceKind(club: "Putter"), .putter)
        XCTAssertEqual(ClubFaceKind(club: nil), .iron)
    }

    func testStrikeFromMeters() throws {
        let strike = try XCTUnwrap(FaceStrike(impactOffset: 0.0084, impactHeight: -0.0031))
        XCTAssertEqual(strike.toe, 8.4, accuracy: 1e-9)
        XCTAssertEqual(strike.high, -3.1, accuracy: 1e-9)
        XCTAssertEqual(strike.summary, "8 mm toward the toe, 3 mm low")
        XCTAssertFalse(strike.isCentered)
        XCTAssertNotNil(strike.effect(on: .driver))
        XCTAssertNil(FaceStrike(impactOffset: 0.01, impactHeight: nil))
    }

    func testCenteredStrike() {
        let strike = FaceStrike(toe: -0.3, high: 0.2)
        XCTAssertTrue(strike.isCentered)
        XCTAssertEqual(strike.summary, "Center of the face")
        XCTAssertNil(strike.effect(on: .iron))
    }

    /// Thin virtual range shots: almost no height and a spin axis near 180°.
    func testTopShotsFromAVirtualRangeSessionStillFly() throws {
        let input = BallFlightInput(ballSpeed: 16.1, launchAngle: 3.1, launchDirection: -1.2, spinRate: 9100,
                                    spinAxis: 179.3, carry: 3.5, carrySide: 0.1, maxHeight: 0.05, total: 21.0, totalSide: 0.4)
        let path = try XCTUnwrap(BallFlight.path(for: input))
        XCTAssertEqual(path.landing.x, 3.5, accuracy: 0.01)
        XCTAssertTrue(path.points.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite && $0.time.isFinite })
        XCTAssertGreaterThan(path.duration, 0)
    }

    func testNonFiniteMeasurementsGiveNoPath() {
        XCTAssertNil(BallFlight.path(for: BallFlightInput(ballSpeed: .nan, carry: 150)))
        XCTAssertNil(BallFlight.path(for: BallFlightInput(ballSpeed: 60, carry: 150, maxHeight: .infinity)))
    }
}
