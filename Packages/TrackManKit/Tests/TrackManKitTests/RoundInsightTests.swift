import XCTest
@testable import TrackManKit

final class RoundInsightTests: XCTestCase {
    private let m = 1 / Units.yardsPerMeter // meters per yard

    private func shot(_ n: Int, from: String, to: String, leftYards: Double) -> Scorecard.HoleShot {
        Scorecard.HoleShot(shotNumber: n, club: nil, launchLie: from, finalLie: to,
                           measurement: .init(distanceFromPin: leftYards * m))
    }

    /// A 400 yard par 4: a drive to 170, an approach that comes up 40 yards
    /// short, a chip to a yard and one putt for par.
    private func leakyApproachHole(_ number: Int) -> Scorecard.Hole {
        Scorecard.Hole(holeNumber: number, par: 4, distance: 400 * m, grossScore: 4, putts: 1,
                       greenInRegulation: false,
                       shots: [shot(1, from: "Tee", to: "Fairway", leftYards: 170),
                               shot(2, from: "Fairway", to: "Fairway", leftYards: 40),
                               shot(3, from: "Fairway", to: "Green", leftYards: 1)])
    }

    private func round(id: String, date: String, gross: Int, putts: Int? = nil, gir: Int? = nil,
                       birdies: Int? = nil, holes: [Scorecard.Hole] = []) -> RoundFacts {
        RoundFacts(id: id, date: utc(date), isCompleted: true, courseName: "Pine Hills", holesPlayed: 18,
                   grossScore: gross, toPar: gross - 72, greensInRegulation: gir, putts: putts, birdies: birdies,
                   holes: holes)
    }

    func testApproachLossIsTracedToItsDistance() {
        let holes = (1...6).map(leakyApproachHole)
        let this = round(id: "r1", date: "2026-12-10T15:00:00Z", gross: 85, holes: holes)
        let insight = RoundInsights.make(this, baseline: [this])!

        XCTAssertTrue(insight.headline.hasPrefix("Approach shots cost you"), insight.headline)
        XCTAssertTrue(insight.headline.contains("vs a tour pro"), insight.headline)
        XCTAssertTrue(insight.headline.hasSuffix("mostly from 150 to 200 yards."), insight.headline)
        // Chipping close is what saved these pars.
        XCTAssertTrue(insight.detail.hasPrefix("Short game was your best part, gaining 3.4"), insight.detail)
        XCTAssertTrue(insight.facts.contains { $0.contains("150 to 200 yards (6 shots)") }, "\(insight.facts)")
    }

    func testScoreIsComparedWithTheUsualRoundOfTheSameLength() {
        let holes = (1...6).map(leakyApproachHole)
        let this = round(id: "r1", date: "2026-12-10T15:00:00Z", gross: 85, holes: holes)
        let earlier = [round(id: "r2", date: "2026-12-01T15:00:00Z", gross: 88),
                       round(id: "r3", date: "2026-11-20T15:00:00Z", gross: 90),
                       round(id: "r4", date: "2026-11-10T15:00:00Z", gross: 86)]
        let insight = RoundInsights.make(this, baseline: earlier)!
        XCTAssertTrue(insight.detail.hasPrefix("You shot 85, 3 strokes better than your recent average of 88.0"), insight.detail)
    }

    func testWithoutTrackedShotsTheBiggestMissFromUsualLeads() {
        let this = round(id: "r1", date: "2026-12-10T15:00:00Z", gross: 92, putts: 38, gir: 5, birdies: 1)
        let earlier = (2...4).map { round(id: "r\($0)", date: "2026-11-0\($0)T15:00:00Z", gross: 86, putts: 30, gir: 6) }
        let insight = RoundInsights.make(this, baseline: earlier)!
        XCTAssertEqual(insight.headline, "You took 38 putts, against your usual 30.")
        XCTAssertEqual(insight.detail, "You shot 92, 6 strokes worse than your recent average of 86.0; 1 birdie on the card.")
    }

    func testNoScoreNoInsight() {
        var this = round(id: "r1", date: "2026-12-10T15:00:00Z", gross: 80)
        this.grossScore = nil
        XCTAssertNil(RoundInsights.make(this, baseline: []))
    }

    func testRewordingMayOnlyUseTheInsightsNumbers() {
        let insight = RoundInsight(headline: "Approach shots cost you 2.1 strokes vs a 15 handicap.",
                                   detail: "You shot 88, 3 strokes better than your recent average of 91.0.",
                                   facts: ["Score 88 (+16 to par) over 18 holes."])
        XCTAssertTrue(RoundInsights.usesOnlyKnownNumbers("Approaches lost 2.1 strokes; 88 beat your usual 91.", insight: insight))
        XCTAssertFalse(RoundInsights.usesOnlyKnownNumbers("Approaches lost 2.4 strokes.", insight: insight))
        XCTAssertFalse(RoundInsights.usesOnlyKnownNumbers("You hit 7 greens.", insight: insight))
    }
}
