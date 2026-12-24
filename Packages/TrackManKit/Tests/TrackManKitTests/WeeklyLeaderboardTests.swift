import XCTest
@testable import TrackManKit

final class WeeklyLeaderboardTests: XCTestCase {
    private let now = utc("2026-12-24T18:00:00Z")
    private let ann = UUID(uuidString: "00000000-0000-0000-0000-00000000000a")!
    private let bob = UUID(uuidString: "00000000-0000-0000-0000-00000000000b")!
    private let cat = UUID(uuidString: "00000000-0000-0000-0000-00000000000c")!

    private func round(_ golfer: UUID, _ gross: Int, net: Int? = nil, holes: Int = 18, par: Int = 72,
                       daysAgo: Double = 1, id: String = "r") -> LeaderboardRound {
        LeaderboardRound(golferID: golfer, roundID: id, playedAt: now.addingTimeInterval(-daysAgo * 86_400),
                         holes: holes, gross: gross, net: net, toPar: gross - par)!
    }

    func testEachGolferIsListedOnceWithTheirBestRound() {
        let board = WeeklyLeaderboard.standings(
            [round(ann, 90, id: "a1"), round(ann, 84, id: "a2"), round(bob, 80, id: "b1")],
            holes: 18, metric: .gross, now: now)
        XCTAssertEqual(board.map(\.round.roundID), ["b1", "a2"])
        XCTAssertEqual(board.map(\.place), ["1", "2"])
    }

    func testNetCanReverseTheOrderAndPickAnotherRound() {
        let rounds = [round(ann, 84, net: 80, id: "a1"), round(ann, 90, net: 70, id: "a2"), round(bob, 80, net: 75, id: "b1")]
        let net = WeeklyLeaderboard.standings(rounds, holes: 18, metric: .net, now: now)
        XCTAssertEqual(net.map(\.round.roundID), ["a2", "b1"])
        XCTAssertEqual(net.map(\.score), [70, 75])
        XCTAssertEqual(net.first?.round.toPar(.net), -2)
        XCTAssertEqual(net.first?.round.toPar(.gross), 18)
    }

    func testOnlyThePastSevenDaysCount() {
        let board = WeeklyLeaderboard.standings(
            [round(ann, 70, daysAgo: 7.1), round(bob, 95, daysAgo: 6.9), round(cat, 60, daysAgo: -1)],
            holes: 18, metric: .gross, now: now)
        XCTAssertEqual(board.map(\.id), [bob])
    }

    func testNineAndEighteenHolesHaveTheirOwnBoards() {
        let rounds = [round(ann, 43, holes: 9, par: 36), round(bob, 44, holes: 9, par: 36), round(cat, 85), round(ann, 60, holes: 14)]
        XCTAssertEqual(WeeklyLeaderboard.standings(rounds, holes: 18, metric: .gross, now: now).map(\.id), [cat])
        XCTAssertEqual(WeeklyLeaderboard.standings(rounds, holes: 9, metric: .gross, now: now).map(\.id), [ann, bob])
        XCTAssertEqual(WeeklyLeaderboard.usualHoles(rounds, now: now), 9)
        XCTAssertEqual(WeeklyLeaderboard.usualHoles([], now: now), 18)
    }

    func testEqualScoresShareAPlace() {
        let board = WeeklyLeaderboard.standings([round(ann, 80, par: 70), round(bob, 80, par: 72), round(cat, 81)],
                                                holes: 18, metric: .gross, now: now)
        XCTAssertEqual(board.map(\.place), ["T1", "T1", "3"])
        XCTAssertEqual(board.first?.id, bob, "the better round against par is listed first")
    }

    func testGolfersWithoutANetScoreAreListedApart() {
        let rounds = [round(ann, 84, net: 72), round(bob, 80), round(cat, 60, daysAgo: 9)]
        XCTAssertEqual(WeeklyLeaderboard.standings(rounds, holes: 18, metric: .net, now: now).map(\.id), [ann])
        XCTAssertEqual(WeeklyLeaderboard.withoutNet(rounds, holes: 18, now: now).map(\.golferID), [bob])
    }

    func testARoundNeedsHolesAndAScore() {
        XCTAssertNil(LeaderboardRound(golferID: ann, roundID: "r", playedAt: now, holes: nil, gross: 80, net: nil, toPar: nil))
        XCTAssertNil(LeaderboardRound(golferID: ann, roundID: "r", playedAt: now, holes: 18, gross: 0, net: nil, toPar: nil))
    }
}
