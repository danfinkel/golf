import XCTest
@testable import TrackManKit

final class CoachLookupsTests: XCTestCase {
    /// Midday, so the day is the same in every time zone tests run in.
    private func day(_ text: String) -> Date { utc("\(text)T12:00:00Z") }

    private func round(_ id: String, _ date: String, course: String = "Pine Hills", gross: Int, toPar: Int,
                       holes: [Scorecard.Hole] = []) -> RoundFacts {
        RoundFacts(id: id, date: day(date), isCompleted: true, courseName: course, holesPlayed: 18, grossScore: gross,
                   toPar: toPar, fairwaysHit: 7, fairwaysLeft: 4, fairwaysRight: 3, greensInRegulation: 6, putts: 34, holes: holes)
    }

    private lazy var rounds = CoachLookups(rounds: [
        round("old", "2026-09-01", gross: 92, toPar: 20),
        round("new", "2026-11-20", gross: 84, toPar: 12,
              holes: [Scorecard.Hole(holeNumber: 1, par: 4, distance: 350, grossScore: 5, putts: 2)]),
        round("away", "2026-10-10", course: "Château Links", gross: 88, toPar: 16),
    ])

    func testRoundsByCourseNewestFirstWithAverages() {
        let text = rounds.findRounds(course: "pine", from: "", to: "", count: 0)
        XCTAssertTrue(text.hasPrefix("2 rounds, newest first:\n2026-11-20, Pine Hills, 18 holes, score 84 (+12), 34 putts, 6 greens, fairways 7 of 14\n2026-09-01"), text)
        XCTAssertTrue(text.contains("18-hole score 88.0 over 2"), text)
        XCTAssertTrue(text.contains("to par per 18 holes +16.0"), text)
        XCTAssertTrue(rounds.findRounds(course: "chateau", from: "", to: "", count: 0).contains("score 88"))
    }

    func testRoundsByDateAndCount() {
        let both = rounds.findRounds(course: "", from: "2026-10-10", to: "2026-11-20", count: 0)
        XCTAssertTrue(both.hasPrefix("2 rounds"), "both end days count: \(both)")
        XCTAssertFalse(both.contains("2026-09-01"))
        let last = rounds.findRounds(course: "", from: "", to: "", count: 1)
        XCTAssertTrue(last.hasPrefix("1 round, newest first:\n2026-11-20"), last)
        XCTAssertFalse(last.contains("Averages"))
    }

    func testMissesSayWhatWouldMatch() {
        XCTAssertTrue(rounds.findRounds(course: "Augusta", from: "", to: "", count: 0).contains("at: Château Links, Pine Hills."))
        XCTAssertEqual(rounds.findRounds(course: "", from: "last month", to: "", count: 0), CoachLookups.dateHelp)
        XCTAssertEqual(rounds.holes(date: "2026-13-01", course: ""), CoachLookups.dateHelp)
        XCTAssertTrue(rounds.holes(date: "2026-11-21", course: "pine").contains("Rounds were on: 2026-11-20, 2026-09-01."))
        XCTAssertEqual(CoachLookups().findRounds(course: "", from: "", to: "", count: 5), "No finished rounds saved.")
        XCTAssertTrue(rounds.strokesGained(part: "chipping", course: "", count: 0).hasPrefix("Unknown part"))
        XCTAssertTrue(rounds.strokesGained(part: "all", course: "", count: 0).contains("tracked shots"))
    }

    func testHolesOfARound() {
        let text = rounds.holes(date: "2026-11-20", course: "")
        XCTAssertTrue(text.contains("ROUND: Pine Hills"), text)
        XCTAssertTrue(text.contains("Holes: 1: par 4 score 5 putts 2 383 yd"), text)
        XCTAssertFalse(text.contains("BASELINE"))
    }

    func testLongListsAreCutButAveragesCoverThemAll() {
        let many = CoachLookups(rounds: (1...14).map { round("r\($0)", String(format: "2026-10-%02d", $0), gross: 80 + $0, toPar: 8 + $0) })
        let text = many.findRounds(course: "", from: "", to: "", count: 0)
        XCTAssertTrue(text.contains("(4 older ones not listed)"), text)
        XCTAssertFalse(text.contains("2026-10-04"), text)
        XCTAssertTrue(text.contains("18-hole score 87.5 over 14"), text)
    }

    /// The distances must be the ones the strokes gained page shows.
    func testStrokesGainedMatchesTheReport() throws {
        let cards = DemoData(now: Date(timeIntervalSince1970: 1_797_000_000)).scorecards
        let facts = try cards.map { RoundFacts(id: $0.id, date: try XCTUnwrap($0.date), holes: $0.holes ?? []) }
        let lookups = CoachLookups(rounds: facts)
        let report = StrokesGained.analyze(facts.map(\.holes))
        XCTAssertGreaterThan(report.holes, 0)

        for category in StrokeCategory.allCases {
            let text = lookups.strokesGained(part: category.rawValue, course: "", count: 0)
            for gain in report.distances(category) {
                XCTAssertTrue(text.contains("\(gain.label): \(CoachContext.signed(gain.per18)) per 18 holes (\(gain.shots) shots"), text)
            }
        }
        let all = lookups.strokesGained(part: "", course: "", count: 0)
        XCTAssertTrue(all.contains("total \(CoachContext.signed(report.totalPer18))"), all)
        let worst = try XCTUnwrap(report.distances.min { $0.per18 < $1.per18 })
        XCTAssertTrue(all.contains("\(worst.category.title), \(worst.label)"), all)
        // The on-device model holds about 4,000 tokens in all.
        XCTAssertLessThan(all.count, 1_500)
        XCTAssertTrue(lookups.strokesGained(part: "Short game", course: "", count: 3).hasPrefix("Last 3 rounds"))
    }

    private lazy var practice: CoachLookups = {
        func shot(_ session: String, _ date: String, _ club: String, _ carry: Double) -> ShotRecord {
            ShotRecord(sessionID: session, date: day(date), club: club, values: [.carry: carry, .clubPath: 2])
        }
        return CoachLookups(practice: [
            shot("a", "2026-10-01", "7Iron", 140), shot("a", "2026-10-01", "7Iron", 150),
            shot("b", "2026-11-01", "7Iron", 155), shot("b", "2026-11-01", "Driver", 220),
        ])
    }()

    func testPracticeByClub() {
        let club = practice.practice(club: "7 iron", metric: "all", from: "", to: "2026-10-31")
        // 145 m = 158.6 yd, spread 5 m = 5.5 yd.
        XCTAssertTrue(club.hasPrefix("7 Iron, 2 practice shots in 1 session, 2026-10-01 to 2026-10-01."), club)
        XCTAssertTrue(club.contains("Carry: 159 yd ± 5"), club)
        XCTAssertTrue(club.contains("Club path: 2.0°"), club)

        let bag = practice.practice(club: "all", metric: "", from: "", to: "")
        XCTAssertTrue(bag.hasPrefix("4 practice shots in 2 sessions"), bag)
        XCTAssertLessThan(bag.range(of: "Driver")!.lowerBound, bag.range(of: "7 Iron")!.lowerBound, "longest first")
    }

    func testPracticeMetricAndMisses() {
        let carry = practice.practice(club: "7Iron", metric: "carry", from: "", to: "")
        XCTAssertTrue(carry.contains("3 shots: average"), carry)
        XCTAssertTrue(carry.contains("by session"), carry)
        XCTAssertTrue(practice.practice(club: "putter", metric: "all", from: "", to: "").contains("Clubs hit: 7Iron, Driver"))
        XCTAssertTrue(practice.practice(club: "all", metric: "swagger", from: "", to: "").hasPrefix("Unknown metric"))
        XCTAssertTrue(practice.practice(club: "all", metric: "all", from: "2026-12-01", to: "").contains("The last were on 2026-11-01."))
    }
}
