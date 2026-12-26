import XCTest
@testable import TrackManKit

final class APITests: XCTestCase {
    private func makeAPI(_ responses: [(Int, String)], tokens: TokenSet) -> (TrackManAPI, StubTransport) {
        let transport = StubTransport(responses)
        let now = Date(timeIntervalSince1970: 0)
        let cookie = HTTPCookie(properties: [.domain: "portal.trackmangolf.com", .path: "/", .name: "s", .value: "1"])!
        let refresher = PortalSessionClient(transport: transport, cookies: { [cookie] }, now: { now })
        let provider = TokenProvider(refresher: refresher, store: InMemoryTokenStore(tokens), now: { now })
        return (TrackManAPI(client: GraphQLClient(transport: transport, tokens: provider)), transport)
    }

    private let valid = TokenSet(accessToken: "AT", expiresAt: .distantFuture)

    func testScorecardsDecodeFromListShape() async throws {
        let json = #"{"data":{"me":{"scorecards":[{"id":"r1","startedAt":"2026-11-23T11:26:56.6687807Z","course":{"displayName":"Bay Harbor"},"numberOfHolesPlayed":9,"isCompleted":true,"stat":{"driveAverage":182.1,"driveMax":192.5}}]}}}"#
        let (api, transport) = makeAPI([(200, json)], tokens: valid)

        let rounds = try await api.scorecards(skip: 0, take: 50)

        XCTAssertEqual(rounds.count, 1)
        XCTAssertEqual(rounds[0].course?.displayName, "Bay Harbor")
        XCTAssertEqual(rounds[0].stat?.driveAverage, 182.1)
        XCTAssertEqual(rounds[0].date, utc("2026-11-23T11:26:56.668Z"))

        let request = transport.recorded[0]
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer AT")
        XCTAssertEqual(request.url?.query, "fe_query=CourseRounds")
        let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
        XCTAssertEqual(body["operationName"] as? String, "CourseRounds")
        XCTAssertEqual((body["variables"] as? [String: Int])?["take"], 50)
    }

    func testScorecardsDecodeFromItemsShape() async throws {
        let json = #"{"data":{"me":{"scorecards":{"items":[{"id":"r1"},{"id":"r2"}]}}}}"#
        let (api, _) = makeAPI([(200, json)], tokens: valid)
        let rounds = try await api.scorecards(skip: 0, take: 50)
        XCTAssertEqual(rounds.map(\.id), ["r1", "r2"])
    }

    func testScorecardShotsDecodeClubData() async throws {
        let json = #"{"data":{"me":{"scorecards":[{"id":"r1","holes":[{"holeNumber":1,"par":4,"grossScore":4,"shots":[{"shotNumber":1,"club":"Driver","measurement":{"ballSpeed":70.1,"carry":220.5,"clubPath":2.3,"faceAngle":-1.1,"faceToPath":-3.4,"attackAngle":1.5,"spinAxis":-4.0}}]}]}]}}}"#
        let (api, transport) = makeAPI([(200, json)], tokens: valid)
        let rounds = try await api.scorecards(skip: 0, take: 50)
        let m = try XCTUnwrap(rounds[0].holes?[0].shots?[0].measurement)
        XCTAssertEqual(m.clubPath, 2.3)
        XCTAssertEqual(m.faceAngle, -1.1)
        XCTAssertEqual(m.faceToPath, -3.4)
        XCTAssertEqual(m.attackAngle, 1.5)
        XCTAssertEqual(m.spinAxis, -4.0)
        XCTAssertNil(m.maxHeight)
        let body = try JSONSerialization.jsonObject(with: transport.recorded[0].httpBody!) as! [String: Any]
        XCTAssertTrue((body["query"] as? String ?? "").contains("faceAngle"))
    }

    func testScorecardsAskForStrikeLocation() async throws {
        let json = #"{"data":{"me":{"scorecards":[{"id":"r1","holes":[{"holeNumber":1,"shots":[{"shotNumber":1,"club":"Driver","measurement":{"impactOffset":0.006,"impactHeight":0.001}}]}]}]}}}"#
        let (api, transport) = makeAPI([(200, json)], tokens: valid)
        let page = try await api.scorecardsReportingClubFields(skip: 0, take: 50)
        XCTAssertNil(page.clubFieldsRejection)
        XCTAssertEqual(try XCTUnwrap(page.cards[0].holes?[0].shots?[0].strike).toe, 6, accuracy: 1e-9)
        let body = try JSONSerialization.jsonObject(with: transport.recorded[0].httpBody!) as! [String: Any]
        XCTAssertTrue((body["query"] as? String ?? "").contains("impactOffset"))
    }

    func testScorecardsAskForShotPositions() async throws {
        let json = #"{"data":{"me":{"scorecards":[{"id":"r1","holes":[{"holeNumber":1,"pinPosition":{"x":1,"y":2,"z":300},"shots":[{"shotNumber":1,"launchPosition":{"x":1,"y":2,"z":0},"finalPosition":null}]}]}]}}}"#
        let (api, transport) = makeAPI([(200, json)], tokens: valid)
        let rounds = try await api.scorecards(skip: 0, take: 50)
        let hole = try XCTUnwrap(rounds[0].holes?[0])
        let shot = try XCTUnwrap(hole.shots?[0])
        XCTAssertEqual(try XCTUnwrap(shot.launchPosition).distance(to: try XCTUnwrap(hole.pinPosition)), 300)
        XCTAssertNil(shot.finalPosition)
        let body = try JSONSerialization.jsonObject(with: transport.recorded[0].httpBody!) as! [String: Any]
        XCTAssertTrue((body["query"] as? String ?? "").contains("finalPosition { x y z }"))
        // Kept when the scorecard is stored on the phone.
        let stored = try JSONDecoder().decode(Scorecard.Hole.self, from: JSONEncoder().encode(hole))
        XCTAssertEqual(stored, hole)
    }

    func testScorecardsKeepClubFieldsWhenOnlyStrikeIsRejected() async throws {
        let positionsRejected = #"{"errors":[{"message":"The field `pinPosition` does not exist on the type `ScorecardHole`."}]}"#
        let rejected = #"{"errors":[{"message":"The field `impactOffset` does not exist on the type `Measurement`."}]}"#
        let ok = #"{"data":{"me":{"scorecards":[{"id":"r1"}]}}}"#
        let (api, transport) = makeAPI([(200, positionsRejected), (200, rejected), (200, ok)], tokens: valid)
        let page = try await api.scorecardsReportingClubFields(skip: 0, take: 50)
        XCTAssertEqual(page.cards.map(\.id), ["r1"])
        XCTAssertNil(page.clubFieldsRejection)
        XCTAssertEqual(transport.recorded.count, 3)
        let retry = try JSONSerialization.jsonObject(with: transport.recorded[2].httpBody!) as! [String: Any]
        let query = retry["query"] as? String ?? ""
        XCTAssertFalse(query.contains("impactOffset"))
        XCTAssertTrue(query.contains("clubPath"))
    }

    func testScorecardsFallBackWhenClubFieldsAreRejected() async throws {
        let strikeRejected = #"{"errors":[{"message":"The field `impactOffset` does not exist on the type `Measurement`."}]}"#
        let rejected = #"{"errors":[{"message":"The field `clubPath` does not exist on the type `Measurement`."}]}"#
        let ok = #"{"data":{"me":{"scorecards":[{"id":"r1"}]}}}"#
        let (api, transport) = makeAPI([(200, strikeRejected), (200, strikeRejected), (200, rejected), (200, ok)], tokens: valid)
        let page = try await api.scorecardsReportingClubFields(skip: 0, take: 50)
        XCTAssertEqual(page.cards.map(\.id), ["r1"])
        XCTAssertEqual(page.clubFieldsRejection, "The field `clubPath` does not exist on the type `Measurement`.")
        XCTAssertEqual(transport.recorded.count, 4)
        let retry = try JSONSerialization.jsonObject(with: transport.recorded[3].httpBody!) as! [String: Any]
        let query = retry["query"] as? String ?? ""
        XCTAssertFalse(query.contains("clubPath"))
        XCTAssertTrue(query.contains("distanceFromPin"))
    }

    func testScorecardsFallBackOnHTTP400() async throws {
        let ok = #"{"data":{"me":{"scorecards":[]}}}"#
        let (api, transport) = makeAPI([(400, #"{"errors":[{"message":"bad field"}]}"#), (200, ok)], tokens: valid)
        let rounds = try await api.scorecards(skip: 0, take: 50)
        XCTAssertTrue(rounds.isEmpty)
        XCTAssertEqual(transport.recorded.count, 2)
    }

    func testActivitiesDecode() async throws {
        let json = #"{"data":{"me":{"activities":{"totalCount":2,"pageInfo":{"hasNextPage":false},"items":[{"__typename":"VirtualRangeSessionActivity","id":"a1","kind":"VIRTUAL_RANGE","time":"2026-11-17T12:48:31.5359259Z","strokeCount":67},{"__typename":"CoursePlayActivity","id":"a2","kind":"COURSE_PLAY","time":"2026-11-18T10:00:00Z"}]}}}}"#
        let (api, _) = makeAPI([(200, json)], tokens: valid)
        let items = try await api.activities(skip: 0, take: 50)
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].strokeCount, 67)
        XCTAssertNil(items[1].strokeCount)
    }

    func test401RefreshesOnceAndRetries() async throws {
        let ok = #"{"data":{"me":{"scorecards":[]}}}"#
        let (api, transport) = makeAPI([
            (401, ""),
            (200, #"{"accessToken":"AT2","expires":3600,"isAuthenticated":true}"#),
            (200, ok),
        ], tokens: valid)

        _ = try await api.scorecards(skip: 0, take: 50)

        let sent = transport.recorded
        XCTAssertEqual(sent.count, 3)
        XCTAssertEqual(sent[1].url?.path, "/api/account/me")
        XCTAssertEqual(sent[2].value(forHTTPHeaderField: "Authorization"), "Bearer AT2")
    }

    func testUnauthenticatedGraphQLErrorRenewsTokenAndRetries() async throws {
        let denied = #"{"data":{"me":null},"errors":[{"message":"The current user is not authorized to access this resource.","path":["me"],"extensions":{"code":"AUTH_NOT_AUTHENTICATED"}}]}"#
        let ok = #"{"data":{"me":{"scorecards":[]}}}"#
        let (api, transport) = makeAPI([
            (200, denied),
            (200, #"{"accessToken":"AT2","expires":3600,"isAuthenticated":true}"#),
            (200, ok),
        ], tokens: valid)

        _ = try await api.scorecards(skip: 0, take: 50)

        XCTAssertEqual(transport.recorded.count, 3)
        XCTAssertEqual(transport.recorded[2].value(forHTTPHeaderField: "Authorization"), "Bearer AT2")
    }

    func testPartialDataWithErrorReportsTheError() async {
        let (api, _) = makeAPI([(200, #"{"data":{"me":null},"errors":[{"message":"Field broke"}]}"#)], tokens: valid)
        do {
            _ = try await api.scorecards(skip: 0, take: 50)
            XCTFail("expected error")
        } catch {
            XCTAssertEqual(error as? APIError, .graphQL(["Field broke"]))
        }
    }

    func testGraphQLErrorsSurface() async {
        let (api, _) = makeAPI([(200, #"{"data":null,"errors":[{"message":"Not authorized"}]}"#)], tokens: valid)
        do {
            _ = try await api.scorecards(skip: 0, take: 50)
            XCTFail("expected error")
        } catch {
            XCTAssertEqual(error as? APIError, .graphQL(["Not authorized"]))
        }
    }

    func testDateParsingHandlesSevenDigitFractions() {
        XCTAssertEqual(TrackManDate.parse("2026-11-24T01:38:55.2193339Z"), TrackManDate.parse("2026-11-24T01:38:55.219Z"))
        XCTAssertNotNil(TrackManDate.parse("2026-11-24T01:38:55Z"))
        XCTAssertNotNil(TrackManDate.parse("2026-11-24T01:38:55.5"))
        XCTAssertNil(TrackManDate.parse(""))
        XCTAssertNil(TrackManDate.parse(nil))
    }

    func testPagingStopsAtKnownItem() async throws {
        struct Item: Identifiable { let id: String }
        var calls: [Int] = []
        let all = (0..<10).map { Item(id: "i\($0)") }
        let fetched = try await Paging.fetchNew(pageSize: 3, knownIDs: ["i4"], fullResync: false) { (skip: Int, take: Int) -> [Item] in
            calls.append(skip)
            return Array(all.dropFirst(skip).prefix(take))
        }
        XCTAssertEqual(calls, [0, 3])
        XCTAssertEqual(fetched.map(\.id), ["i0", "i1", "i2", "i3", "i4", "i5"])

        let everything = try await Paging.fetchNew(pageSize: 3, knownIDs: ["i4"], fullResync: true) { (skip: Int, take: Int) -> [Item] in
            Array(all.dropFirst(skip).prefix(take))
        }
        XCTAssertEqual(everything.count, 10)
    }
}
