import XCTest
@testable import TrackManKit

final class BagMetricsTests: XCTestCase {
    private func shots(_ club: String, carriesYards: [Double]) -> [ShotRecord] {
        carriesYards.enumerated().map { index, yards in
            ShotRecord(sessionID: "s", date: Date(timeIntervalSince1970: Double(index)), club: club,
                       values: [.carry: yards / Units.yardsPerMeter, .carrySide: Double(index % 2 == 0 ? 5 : -5)])
        }
    }

    func testOrdersClubsAndMeasuresGaps() {
        let all = shots("7Iron", carriesYards: [150, 152, 155, 158, 160])
            + shots("Driver", carriesYards: [240, 245, 250, 255, 260])
            + shots("6Iron", carriesYards: [154, 156, 160, 162, 165])
            + shots("PitchingWedge", carriesYards: [110, 112, 115, 118, 120])
        let report = BagMetrics.report(all)
        XCTAssertEqual(report.clubs.map(\.club), ["Driver", "6Iron", "7Iron", "PitchingWedge"])
        XCTAssertEqual(report.clubs[0].medianCarry, 250, accuracy: 0.01)
        XCTAssertEqual(report.clubs[0].lowCarry, 245, accuracy: 0.01)
        XCTAssertEqual(report.clubs[0].highCarry, 255, accuracy: 0.01)
        XCTAssertEqual(report.gaps.count, 3)
        XCTAssertEqual(report.gaps[0].kind, .wide)
        XCTAssertEqual(report.gaps[1].yards, 5, accuracy: 0.01)
        XCTAssertEqual(report.gaps[1].kind, .overlap)
        XCTAssertEqual(report.gaps[2].kind, .wide)
        XCTAssertEqual(report.tightest?.shorter, "7Iron")
        XCTAssertEqual(report.widest?.longer, "Driver")
    }

    func testDropsPutterUnknownAndSmallSamples() {
        let all = shots("Putter", carriesYards: [5, 5, 5, 5, 5])
            + shots("Unknown", carriesYards: [100, 100, 100, 100, 100])
            + shots("3Wood", carriesYards: [220, 225])
            + shots("8Iron", carriesYards: [140, 141, 142, 143, 144])
        XCTAssertEqual(BagMetrics.report(all).clubs.map(\.club), ["8Iron"])
        XCTAssertTrue(BagMetrics.report(all).gaps.isEmpty)
    }

    func testGapKinds() {
        XCTAssertEqual(BagGap(longer: "a", shorter: "b", yards: 12, rangesOverlap: true).kind, .good)
        XCTAssertEqual(BagGap(longer: "a", shorter: "b", yards: 5, rangesOverlap: false).kind, .tight)
        XCTAssertEqual(BagGap(longer: "a", shorter: "b", yards: 25, rangesOverlap: false).kind, .wide)
    }

    func testLeastConsistentIsRelativeSpread() {
        let all = shots("Driver", carriesYards: [240, 245, 250, 255, 260])
            + shots("SandWedge", carriesYards: [60, 70, 80, 90, 100])
        XCTAssertEqual(BagMetrics.report(all).leastConsistent?.club, "SandWedge")
    }
}
