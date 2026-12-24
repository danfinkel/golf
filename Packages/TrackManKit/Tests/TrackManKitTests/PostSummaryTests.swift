import XCTest
@testable import TrackManKit

final class PostSummaryTests: XCTestCase {
    private func sampleRound(completed: Bool = true, holesPlayed: Int = 18) -> RoundFacts {
        let holes = (1...18).reversed().map { n in
            Scorecard.Hole(holeNumber: n, par: n % 3 == 0 ? 3 : 4, distance: 320.04, grossScore: 5, putts: 2,
                           shots: [Scorecard.HoleShot(shotNumber: 1, club: "Driver", total: 230)])
        }
        return RoundFacts(id: "round-123", date: utc("2026-11-20T15:00:00Z"), isCompleted: completed,
                          courseName: " Pine Hills ", teeName: "Blue", holesPlayed: holesPlayed,
                          grossScore: 90, toPar: 22, netScore: 78, courseHandicap: 12.4,
                          outScore: 45, inScore: 45, fairwaysHit: 7, fairwaysLeft: 4, fairwaysRight: 3,
                          greensInRegulation: 5, putts: 36, eagles: 0, birdies: 1, pars: 6, bogeys: 8,
                          doubleBogeys: 2, triplesOrWorse: 1, driveAverageMeters: 221.5, driveMaxMeters: 250,
                          holes: holes)
    }

    func testRoundSummaryCarriesTheScorecardButNotShots() throws {
        let summary = try XCTUnwrap(PostSummaries.round(sampleRound()))
        XCTAssertEqual(summary.course, "Pine Hills")
        XCTAssertEqual(summary.par, 66)                       // six par 3s and twelve par 4s
        XCTAssertEqual(summary.gross, 90)
        XCTAssertEqual(summary.yards, 6300)                   // eighteen 350-yard holes
        XCTAssertEqual(summary.fairways, RoundSummary.Fairways(hit: 7, left: 4, right: 3))
        XCTAssertEqual(summary.scoring?.triplesPlus, 1)
        XCTAssertEqual(summary.holes?.map(\.number), Array(1...18))
        XCTAssertEqual(summary.holes?.first, RoundSummary.Hole(number: 1, par: 4, score: 5, putts: 2))

        let json = String(decoding: try PostSummaries.encoder().encode(summary), as: UTF8.self)
        XCTAssertFalse(json.contains("Driver"), "no shot data in the summary")
        XCTAssertFalse(json.contains("round-123"), "no TrackMan id in the summary")
        XCTAssertTrue(json.contains("\"drive_avg_m\":221.5"))
        XCTAssertTrue(json.contains("\"out_score\":45"))
    }

    func testHandicapIsHiddenUnlessSharedOn() throws {
        let hidden = try XCTUnwrap(PostSummaries.round(sampleRound()))
        XCTAssertNil(hidden.net)
        XCTAssertNil(hidden.courseHandicap)

        let shown = try XCTUnwrap(PostSummaries.round(sampleRound(), options: .init(includeHandicap: true)))
        XCTAssertEqual(shown.net, 78)
        XCTAssertEqual(shown.courseHandicap, 12.4)
    }

    func testNetScoreCanBeAddedToAndTakenOffASharedRound() throws {
        let shared = try XCTUnwrap(PostSummaries.round(sampleRound()))
        let added = shared.withHandicap(from: sampleRound())
        XCTAssertEqual(added.net, 78)
        XCTAssertEqual(added.courseHandicap, 12.4)
        XCTAssertEqual(added.withHandicap(from: nil), shared, "nothing else on the card changes")

        let json = String(decoding: try PostSummaries.encoder().encode(added.withHandicap(from: nil)), as: UTF8.self)
        XCTAssertFalse(json.contains("\"net\""))
        XCTAssertFalse(json.contains("course_handicap"))
    }

    func testHolesCanBeLeftOut() throws {
        let summary = try XCTUnwrap(PostSummaries.round(sampleRound(), options: .init(includeHoles: false)))
        XCTAssertNil(summary.holes)
        XCTAssertEqual(summary.par, 66, "par still comes from the holes")
    }

    func testUnfinishedRoundsCannotBeShared() {
        XCTAssertNil(PostSummaries.round(sampleRound(completed: false, holesPlayed: 12)))
        XCTAssertNil(PostSummaries.roundPost(sampleRound(completed: false, holesPlayed: 12), visibility: .followers))
    }

    func testEmptyStatsAreOmitted() throws {
        let bare = RoundFacts(id: "r", date: utc("2026-11-20T15:00:00Z"), isCompleted: true, grossScore: 80)
        let summary = try XCTUnwrap(PostSummaries.round(bare))
        XCTAssertNil(summary.fairways)
        XCTAssertNil(summary.scoring)
        XCTAssertNil(summary.holes)
        XCTAssertNil(summary.par)
    }

    func testSourceIDIsStableAndOneWay() {
        let a = PostSummaries.sourceID(forTrackManID: "round-123")
        XCTAssertEqual(a, PostSummaries.sourceID(forTrackManID: "round-123"))
        XCTAssertNotEqual(a, PostSummaries.sourceID(forTrackManID: "round-124"))
        XCTAssertEqual(a.count, 64)
        XCTAssertFalse(a.contains("round"))
    }

    func testRoundPostRow() throws {
        let post = try XCTUnwrap(PostSummaries.roundPost(sampleRound(), visibility: .followers, caption: "  New PB on the back nine  "))
        XCTAssertEqual(post.kind, .round)
        XCTAssertEqual(post.caption, "New PB on the back nine")
        XCTAssertEqual(post.courseName, "Pine Hills")
        XCTAssertEqual(post.sourceId, PostSummaries.sourceID(forTrackManID: "round-123"))

        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: PostSummaries.encoder().encode(post)) as? [String: Any])
        XCTAssertEqual(object["visibility"] as? String, "followers")
        XCTAssertEqual(object["kind"] as? String, "round")
        XCTAssertEqual(object["source"] as? String, "trackman")
        XCTAssertEqual(object["played_at"] as? String, "2026-11-20T15:00:00Z")
        XCTAssertEqual(object["gross_score"] as? Int, 90)
        XCTAssertEqual(object["summary_version"] as? Int, 1)
        XCTAssertNil(object["owner_id"], "left to the database default, auth.uid()")
        XCTAssertNotNil(object["summary"] as? [String: Any])
    }

    func testBlankCaptionIsDropped() throws {
        let post = try XCTUnwrap(PostSummaries.roundPost(sampleRound(), visibility: .onlyMe, caption: "   "))
        XCTAssertNil(post.caption)
        XCTAssertEqual(PostVisibility.onlyMe.rawValue, "only_me")
    }

    func testPracticeSummaryAveragesPerClub() {
        let day = utc("2026-11-21T18:00:00Z")
        let shots = [
            ShotSample(date: day, club: "Driver", ballSpeed: 65, smashFactor: 1.44, carry: 220),
            ShotSample(date: day, club: "Driver", ballSpeed: 69, smashFactor: 1.48, carry: 240),
            ShotSample(date: day, club: "7Iron", ballSpeed: 50, smashFactor: 1.33, carry: 150),
            ShotSample(date: day, club: "PitchingWedge"),
        ]
        let summary = PostSummaries.practice(kind: "VIRTUAL_RANGE", shots: shots)
        XCTAssertEqual(summary.sessionKind, "Virtual range")
        XCTAssertEqual(summary.shots, 4)
        XCTAssertEqual(summary.topBallSpeedMps, 69)
        XCTAssertEqual(summary.clubs.map(\.club), ["Driver", "7Iron", "PitchingWedge"])
        XCTAssertEqual(summary.clubs[0].shots, 2)
        XCTAssertEqual(summary.clubs[0].avgCarryM, 230)
        XCTAssertEqual(summary.clubs[0].avgBallSpeedMps, 67)
        XCTAssertEqual(try XCTUnwrap(summary.clubs[0].avgSmash), 1.46, accuracy: 1e-9)
        XCTAssertNil(summary.clubs[2].avgCarryM)
    }

    func testPracticePostRow() throws {
        let day = utc("2026-11-21T18:00:00Z")
        let post = PostSummaries.practicePost(sessionID: "session-9", date: day, kind: nil,
                                              shots: [ShotSample(date: day, club: "Driver", carry: 200)],
                                              visibility: .everyone)
        XCTAssertEqual(post.kind, .practice)
        XCTAssertEqual(post.shotCount, 1)
        XCTAssertNil(post.summary.sessionKind)

        let json = String(decoding: try PostSummaries.encoder().encode(post), as: UTF8.self)
        XCTAssertTrue(json.contains("\"avg_carry_m\":200"))
        XCTAssertFalse(json.contains("session-9"))
    }

    func testSummaryRoundTripsThroughJSON() throws {
        let summary = try XCTUnwrap(PostSummaries.round(sampleRound()))
        let data = try PostSummaries.encoder().encode(summary)
        XCTAssertEqual(try PostSummaries.decoder().decode(RoundSummary.self, from: data), summary)
    }
}

final class PostDecodingTests: XCTestCase {
    func testDecoderReadsPostgresTimestamps() throws {
        struct Row: Decodable { let at: Date }
        let json = #"[{"at":"2026-11-30T02:49:40.123456+00:00"},{"at":"2026-11-20T15:00:00+00:00"}]"#
        let rows = try PostSummaries.decoder().decode([Row].self, from: Data(json.utf8))
        XCTAssertEqual(rows[1].at, utc("2026-11-20T15:00:00Z"))
        XCTAssertEqual(rows[0].at.timeIntervalSince(utc("2026-11-30T02:49:40Z")), 0.123, accuracy: 0.001)
    }

    func testPlainEncoderStillWritesSnakeCase() throws {
        // The Supabase SDK may encode with a plain JSONEncoder.
        let summary = PostSummaries.practice(kind: nil, shots: [ShotSample(date: Date(), club: "Driver", ballSpeed: 60, carry: 200)])
        let json = String(decoding: try JSONEncoder().encode(summary), as: UTF8.self)
        XCTAssertTrue(json.contains("\"top_ball_speed_mps\""))
        XCTAssertTrue(json.contains("\"avg_carry_m\""))
    }
}
