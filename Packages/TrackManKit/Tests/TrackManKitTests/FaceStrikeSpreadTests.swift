import XCTest
@testable import TrackManKit

final class FaceStrikeSpreadTests: XCTestCase {
    func testEmptyHasNoSpread() {
        XCTAssertNil(FaceStrikeSpread([]))
    }

    func testAverageCenteredAndSpread() throws {
        let strikes = [FaceStrike(toe: 2, high: 0), FaceStrike(toe: 10, high: -4),
                       FaceStrike(toe: 6, high: 2), FaceStrike(toe: -2, high: 2)]
        let spread = try XCTUnwrap(FaceStrikeSpread(strikes))
        XCTAssertEqual(spread.count, 4)
        XCTAssertEqual(spread.centered, 2)
        XCTAssertEqual(spread.headline, "50% centered")
        XCTAssertEqual(spread.average.toe, 4, accuracy: 1e-9)
        XCTAssertEqual(spread.average.high, 0, accuracy: 1e-9)
        // Toe values 2, 10, 6, -2 around 4: sample SD sqrt(80/3).
        XCTAssertEqual(spread.spreadToe, (80.0 / 3).squareRoot(), accuracy: 1e-9)
        XCTAssertEqual(spread.spreadHigh, (24.0 / 3).squareRoot(), accuracy: 1e-9)
        XCTAssertEqual(spread.sigmaRadius, (104.0 / 3).squareRoot(), accuracy: 1e-9)
        XCTAssertEqual(spread.summary, "2 of 4 centered, on average 4 mm toward the toe. Most strikes land within 5 mm heel to toe and 3 mm up and down of that.")
    }

    func testOneStrikeHasNoScatter() throws {
        let spread = try XCTUnwrap(FaceStrikeSpread([FaceStrike(toe: 0, high: 0)]))
        XCTAssertEqual(spread.spreadToe, 0)
        XCTAssertEqual(spread.sigmaRadius, 0)
        XCTAssertEqual(spread.grade, "Tight")
        XCTAssertEqual(spread.summary, "1 of 1 centered, on average right at the center.")
    }

    func testCourseShotDecodesImpact() throws {
        let json = #"{"shotNumber":1,"club":"Driver","measurement":{"impactOffset":0.004,"impactHeight":-0.002}}"#
        let shot = try JSONDecoder().decode(Scorecard.HoleShot.self, from: Data(json.utf8))
        let strike = try XCTUnwrap(shot.strike)
        XCTAssertEqual(strike.toe, 4, accuracy: 1e-9)
        XCTAssertEqual(strike.high, -2, accuracy: 1e-9)
    }
}
