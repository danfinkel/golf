import XCTest
@testable import TrackManKit

final class ChallengeTests: XCTestCase {
    private let dan = UUID(uuidString: "00000000-0000-0000-0000-00000000000D")!
    private let sam = UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!
    private let maya = UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!
    private let accepted = Date(timeIntervalSince1970: 1_798_000_000) // 2026-12-23 04:26 UTC
    private let pars = [4, 4, 3, 5, 4, 4, 5, 3, 4]
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }
    private func hours(_ n: Double) -> Date { accepted.addingTimeInterval(n * 3600) }

    private func entry(_ scores: [Int], net: Int?, first: Int = 1, indexes: [Int]? = nil, course: String? = "Pine Hollow GC",
                       at date: Date? = nil, id: String? = nil) -> ChallengeEntry {
        let gross = scores.reduce(0, +)
        return ChallengeEntry(sourceID: id, playedAt: date ?? accepted, course: course, tee: "Blue", gross: gross, net: net, toPar: gross - 36,
                              holes: scores.enumerated().map { .init(number: first + $0.offset, par: pars[$0.offset], score: $0.element, index: indexes?[$0.offset]) })
    }

    private func challenge(metric: ChallengeMetric = .net, course: String? = "Pine Hollow GC", holes: ChallengeHoles = .front,
                           sam samEntry: ChallengeEntry? = nil, maya mayaPlayer: ChallengePlayer? = nil) -> Challenge {
        let target = entry([5, 4, 4, 6, 4, 5, 7, 3, 5], net: 34)
        return Challenge(id: UUID(), creatorID: dan, targetID: dan, course: course, holes: holes, metric: metric,
                         createdAt: accepted, endsAt: hours(14 * 24),
                         players: [ChallengePlayer(id: dan, username: "dan", displayName: "Dan F", status: .accepted, acceptedAt: accepted, entry: target),
                                   ChallengePlayer(id: sam, username: "sam", displayName: "Sam Lee", status: .accepted, acceptedAt: accepted, entry: samEntry)]
                             + (mayaPlayer.map { [$0] } ?? []))
    }

    // Hardest six holes: 1, 2, 4, 5, 7, 9.
    private let indexes = [1, 3, 17, 5, 7, 13, 9, 15, 11]
    private var samsRound: ChallengeEntry { entry([5, 5, 3, 5, 4, 4, 5, 4, 4], net: 33, indexes: indexes) }

    // MARK: Result

    func testGoalIsInStrokesYouCount() throws {
        let goal = try XCTUnwrap(challenge().goal(strokes: 6))
        XCTAssertEqual(goal.winning, 39)
        XCTAssertEqual(goal.halving, 40)
        XCTAssertEqual(challenge().goal(strokes: nil)?.winning, 33, "Without a handicap to go by, the goal stays net")
        XCTAssertEqual(challenge(metric: .gross).goal(strokes: 6)?.winning, 42)
        XCTAssertEqual(challenge(course: nil).goal(strokes: 6)?.winning, -3, "Any course: net against par")
        XCTAssertEqual(challenge().slips.map(\.number), [7, 1])
    }

    func testStandingsAndOutcome() {
        let waiting = ChallengePlayer(id: maya, username: "maya", displayName: "Maya T", status: .accepted, acceptedAt: accepted)
        let three = challenge(sam: samsRound, maya: waiting)
        XCTAssertEqual(three.standings.map(\.player.username), ["sam", "dan", "maya"])
        XCTAssertEqual(three.standings.map(\.place), ["1", "2", nil])
        XCTAssertEqual(three.outcome(for: dan, against: sam), .lost(by: 1))
        XCTAssertNil(three.outcome(for: sam, against: maya))
        XCTAssertFalse(three.isOver(now: hours(1)))
        XCTAssertTrue(three.isOver(now: hours(16 * 24)))
        XCTAssertTrue(challenge(sam: samsRound).isOver(now: hours(1)), "Two players: over as soon as both have played")
        let tie = challenge(sam: entry([5, 5, 3, 5, 4, 4, 5, 4, 5], net: 34))
        XCTAssertEqual(tie.standings.map(\.place), ["T1", "T1"])
        XCTAssertEqual(tie.outcome(for: sam, against: dan), .halved)
    }

    func testRivalries() {
        let lost = challenge(sam: entry([6, 6, 4, 6, 5, 5, 6, 4, 5], net: 41))
        let all = Rivalry.all(for: dan, in: [challenge(sam: samsRound), challenge(sam: samsRound), lost, challenge()])
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(all.first?.label, "Sam leads 2–1")
        XCTAssertEqual(Rivalry.all(for: sam, in: [lost, challenge(sam: samsRound)]).first?.label, "All square 1–1")
    }

    // MARK: Replay

    func testReplayTellsTheMatch() throws {
        let replay = try XCTUnwrap(ChallengeReplay(challenge(sam: samsRound), me: sam, opponent: dan))
        XCTAssertEqual(replay.holes.map(\.mine), [4, 4, 3, 4, 3, 4, 4, 4, 3])
        XCTAssertEqual(replay.holes.map(\.theirs), [4, 3, 3, 5, 3, 4, 6, 2, 4])
        XCTAssertEqual(replay.holes.map(\.lead), [0, -1, -1, 0, 0, 0, 2, 0, 1])
        XCTAssertEqual(replay.headline(after: 0, opponent: "Dan"), "Your round is in")
        XCTAssertEqual(replay.headline(after: 2, opponent: "Dan"), "Dan leads by 1 after 2")
        XCTAssertEqual(replay.headline(after: 4, opponent: "Dan"), "All square after 4")
        XCTAssertEqual(replay.headline(after: 9, opponent: "Dan"), "You beat Dan by 1 on the last hole")
        let other = try XCTUnwrap(ChallengeReplay(challenge(sam: samsRound), me: dan, opponent: sam))
        XCTAssertEqual(other.headline(after: 9, opponent: "Sam"), "Sam wins by 1 on the last hole")
    }

    func testReplayNeedsHolesThatAddUp() {
        var typed = samsRound
        typed.holes = nil
        XCTAssertNil(ChallengeReplay(challenge(sam: typed), me: sam, opponent: dan))
        var wrong = samsRound
        wrong.gross += 1
        wrong.net = wrong.net.map { $0 + 2 }
        XCTAssertNil(ChallengeReplay(challenge(sam: wrong), me: sam, opponent: dan), "Holes that disagree with the total")
        XCTAssertNil(ChallengeReplay(challenge(course: nil, sam: samsRound), me: sam, opponent: dan))
    }

    func testStrokesAlwaysAddUp() {
        let numbers = Array(1...9)
        let index = Dictionary(uniqueKeysWithValues: zip(numbers, indexes))
        for strokes in -5...30 {
            XCTAssertEqual(ChallengeReplay.allocate(strokes, over: numbers, indexes: index).values.reduce(0, +), strokes)
            XCTAssertEqual(ChallengeReplay.allocate(strokes, over: numbers, indexes: [:]).values.reduce(0, +), strokes)
        }
        XCTAssertEqual(ChallengeReplay.allocate(10, over: numbers, indexes: index)[1], 2, "The hardest hole gets the second stroke")
        XCTAssertEqual(ChallengeReplay.allocate(-1, over: numbers, indexes: index)[3], -1, "A plus handicap gives back on the easiest")
    }

    // MARK: Matching

    private func round(_ id: String, _ holes: ChallengeHoles = .front, course: String? = "Pine Hollow GC", at date: Date,
                       exact: Bool = true, net: Int? = 33) -> ChallengeMatcher.Round {
        ChallengeMatcher.Round(id: id, holes: holes,
                               entry: entry([5, 5, 3, 5, 4, 4, 5, 4, 4], net: net, first: holes == .back ? 10 : 1, course: course, at: date, id: "h" + id),
                               hasExactTime: exact)
    }

    private func match(_ rounds: [ChallengeMatcher.Round], _ c: Challenge? = nil, not: Set<String> = [], now: Date? = nil) -> ChallengeMatcher.Match? {
        ChallengeMatcher.match(c ?? challenge(), me: sam, rounds: rounds, notThese: not, now: now ?? hours(48), calendar: utc)
    }

    func testFirstFittingRoundCounts() {
        let first = round("first", at: hours(5))
        let others = [round("second", at: hours(9)), round("early", at: hours(-1)), round("back", .back, at: hours(2)),
                      round("elsewhere", course: "Cedar Ridge", at: hours(3)), round("full", .eighteen, at: hours(4))]
        XCTAssertEqual(match(others + [first]), .counts(first))
        XCTAssertNil(match(Array(others.dropFirst())))
        XCTAssertNil(match([round("late", at: hours(15 * 24))], now: hours(14.5 * 24)))
        XCTAssertEqual(match([first], now: hours(14.5 * 24)), .counts(first), "Played in time, synced late")
        XCTAssertNil(match([first], now: hours(16 * 24)))
        XCTAssertNil(ChallengeMatcher.match(challenge(), me: dan, rounds: [first], now: hours(48)), "The target's own rounds don't count")
        XCTAssertNil(match([first], challenge(sam: samsRound)), "Already played")
    }

    func testDoubtsAsk() {
        let close = round("close", course: "Pine Hollow", at: hours(5))
        XCTAssertEqual(match([close, round("later", at: hours(6))]), .ask(close, .courseName))
        XCTAssertEqual(match([close, round("later", at: hours(6))], not: ["close"]), .counts(round("later", at: hours(6))))
        let unknown = round("unknown", .nine, at: hours(5))
        XCTAssertEqual(match([unknown]), .ask(unknown, .whichNine))
        // A file with only the day: midnight, before they accepted at 04:26.
        let day = round("day", at: utc.startOfDay(for: accepted), exact: false)
        XCTAssertEqual(match([day]), .ask(day, .sameDay))
        let tomorrow = round("tomorrow", at: utc.startOfDay(for: hours(24)), exact: false)
        XCTAssertEqual(match([tomorrow]), .counts(tomorrow))
    }

    func testOtherParsAreAnotherCourse() {
        var other = round("other", course: "Pine Hollow West", at: hours(5))
        XCTAssertEqual(match([other]), .ask(other, .courseName))
        var holes = other.entry
        holes.holes?[2].par = 4
        other = ChallengeMatcher.Round(id: "other", holes: .front, entry: holes, hasExactTime: true)
        XCTAssertNil(match([other]))
    }

    func testAnyCourseNeedsNetAndPar() {
        let any = challenge(course: nil)
        let back = round("back", .back, course: "Cedar Ridge", at: hours(5))
        XCTAssertEqual(match([back], any), .counts(back))
        XCTAssertNil(match([round("gross", course: "Cedar Ridge", at: hours(5), net: nil)], any))
    }

    func testRemovedRoundsStayOut() {
        var c = challenge()
        c.players[1].removed = ["hfirst"]
        XCTAssertNil(match([round("first", at: hours(5))], c))
    }

    func testCourseNames() {
        for (a, b) in [("Pine Hollow GC", "Pine Hollow Golf Club"), ("Hillcrest C.C.", "Hillcrest Country Club "), ("Hillerød Golf Klub", "hillerod golf klub"),
                       ("Deal Golf & Country Club", "Deal Golf and Country Club"), ("Pinehurst No.2", "Pinehurst No. 2")] {
            XCTAssertEqual(CourseNames.compare(a, b), .same, "\(a) / \(b)")
        }
        for (a, b) in [("Bethpage Black", "Bethpage State Park - Black Course"), ("Pinehurst", "Pinehurst No.2"), ("Aronimink Golf Club", "Aronimink")] {
            XCTAssertEqual(CourseNames.compare(a, b), .close, "\(a) / \(b)")
        }
        for (a, b) in [("Bethpage Black", "Bethpage Red"), ("Pinehurst No.2", "Pinehurst No.4"), ("St Andrews Old Course", "St Andrews New Course"),
                       ("The Golf Club", "Golf Club of Houston"), ("Pine Hollow", "")] {
            XCTAssertEqual(CourseNames.compare(a, b), .different, "\(a) / \(b)")
        }
    }

    func testUsualStrokes() {
        XCTAssertEqual(ChallengeMatcher.usualStrokes([round("a", at: hours(1)), round("b", at: hours(2), net: 31)], holes: .back), 8)
        XCTAssertEqual(ChallengeMatcher.usualStrokes([round("a", at: hours(1))], holes: .eighteen), 12)
        XCTAssertNil(ChallengeMatcher.usualStrokes([round("a", at: hours(1), net: nil)], holes: .front))
    }

    func testRoundFromFacts() throws {
        let holes = pars.enumerated().map { Scorecard.Hole(holeNumber: $0.offset + 10, par: $0.element, strokeIndex: $0.offset + 1, grossScore: 5) }
        var facts = RoundFacts(id: "x", date: accepted, courseName: " Deal ", holesPlayed: 9, grossScore: 45, netScore: 36, holes: holes)
        let round = try XCTUnwrap(ChallengeMatcher.Round(facts))
        XCTAssertEqual(round.holes, .back)
        XCTAssertEqual(round.entry.course, "Deal")
        XCTAssertEqual(round.entry.source, .trackman)
        XCTAssertEqual(round.entry.sourceID, PostSummaries.sourceID(forTrackManID: "x"))
        facts.holesPlayed = 6
        XCTAssertNil(ChallengeMatcher.Round(facts))
    }

    // MARK: JSON

    func testReadsTheServersRow() throws {
        let json = """
        [{"id": "6f0c7c1e-0000-4000-8000-000000000001", "creator_id": "00000000-0000-0000-0000-00000000000d",
          "target_id": "00000000-0000-0000-0000-00000000000d", "course": null, "holes": "front", "metric": "net", "message": null,
          "created_at": "2027-01-01T17:40:00.123456+00:00", "ends_at": "2027-01-15T17:40:00+00:00",
          "players": [{"id": "00000000-0000-0000-0000-00000000000d", "username": "dan", "display_name": "Dan", "status": "accepted",
            "accepted_at": "2027-01-01T17:40:00.123456+00:00", "removed_count": 0, "removed": [],
            "entry": {"gross": 43, "net": 34, "to_par": 7, "played_at": "2027-01-01T15:00:00Z", "source": "new one",
                      "holes": [{"par": 4, "score": 5, "number": 1, "putts": 2}]}},
            {"id": "00000000-0000-0000-0000-00000000000a", "username": "sam", "display_name": "Sam", "status": "invited",
             "accepted_at": null, "entry": null, "removed_count": 0, "removed": []}]}]
        """
        let challenge = try XCTUnwrap(PostSummaries.decoder().decode([Challenge].self, from: Data(json.utf8)).first)
        XCTAssertEqual(challenge.target?.entry?.netToPar, -2)
        XCTAssertEqual(challenge.target.flatMap { $0.entry.flatMap(challenge.scoreLabel) }, "-2")
        XCTAssertNil(challenge.target?.entry?.source)
        XCTAssertEqual(challenge.player(sam)?.status, .invited)
    }
}
