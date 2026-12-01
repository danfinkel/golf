import XCTest
@testable import TrackManKit

final class ShotToolkitTests: XCTestCase {
    private func toolkit() -> ShotToolkit {
        let shots: [ShotRecord] = (0..<10).map { (i: Int) -> ShotRecord in
            let x = Double(i)
            let session = i < 5 ? "a" : "b"
            let club = i % 2 == 0 ? "7Iron" : "Driver"
            let path: Double = x - 5
            let side: Double = path * 2
            let carry: Double = 140 + x
            let values: [ShotMetric: Double] = [.clubPath: path, .carrySide: side, .carry: carry]
            return ShotRecord(sessionID: session, date: Date(timeIntervalSince1970: x * 86_400), club: club, values: values)
        }
        return ShotToolkit(shots: shots)
    }

    func testMetricAndClubNames() {
        XCTAssertEqual(ShotToolkit.metric(named: "clubPath"), .clubPath)
        XCTAssertEqual(ShotToolkit.metric(named: "Club path"), .clubPath)
        XCTAssertNil(ShotToolkit.metric(named: "swagger"))
        let kit = toolkit()
        XCTAssertEqual(kit.club(named: "7 iron"), .some("7Iron"))
        XCTAssertEqual(kit.club(named: "all"), .some(nil))
        XCTAssertNil(kit.club(named: "5 wood"))
    }

    func testTextTools() {
        let kit = toolkit()
        XCTAssertTrue(kit.overview.contains("10 shots from 2 sessions"))
        XCTAssertTrue(kit.overview.contains("clubPath = Club path"))
        XCTAssertTrue(kit.describe(metric: "carry", club: "driver").contains("5 shots"))
        XCTAssertTrue(kit.relate(x: "clubPath", y: "carrySide", club: "all").contains("r = 1.00"))
        XCTAssertTrue(kit.trend(metric: "carry", club: "").contains("by session"))
        XCTAssertTrue(kit.describe(metric: "swagger", club: "").hasPrefix("Unknown metric"))
        XCTAssertTrue(kit.describe(metric: "carry", club: "putter").hasPrefix("No club"))
    }

    func testCharts() {
        let kit = toolkit()
        if case .scatter(_, let r)? = kit.chart(kind: "scatter", metric: "carrySide", second: "clubPath", club: "all") {
            XCTAssertEqual(r.points.count, 10)
        } else { XCTFail("expected scatter") }
        if case .trend(_, _, let points)? = kit.chart(kind: "trend", metric: "carry", second: "", club: "all") {
            XCTAssertEqual(points.count, 2)
        } else { XCTFail("expected trend") }
        XCTAssertNotNil(kit.chart(kind: "histogram", metric: "carry", second: "", club: "7Iron"))
        XCTAssertNil(kit.chart(kind: "scatter", metric: "carry", second: "carry", club: "all"))
    }
}
