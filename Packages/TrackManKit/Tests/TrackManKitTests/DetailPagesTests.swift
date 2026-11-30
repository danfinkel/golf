import XCTest
@testable import TrackManKit

final class DetailPagesTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func activity(_ time: String, strokes: Int, putting: Bool = false) -> ActivitySample {
        ActivitySample(id: time, typename: putting ? "PerformancePuttingSessionActivity" : "VirtualRangeSessionActivity",
                       kind: putting ? "PERFORMANCE_PUTTING" : "VIRTUAL_RANGE", date: utc(time), strokeCount: strokes)
    }

    func testMonthlySwingsIncludesEmptyMonths() {
        let activities = [
            activity("2026-09-03T10:00:00Z", strokes: 50),
            activity("2026-11-02T10:00:00Z", strokes: 40),
            activity("2026-11-02T16:00:00Z", strokes: 10),
            activity("2026-11-05T10:00:00Z", strokes: 30),
            activity("2026-11-06T10:00:00Z", strokes: 99, putting: true),
            activity("2025-01-01T10:00:00Z", strokes: 500), // before the window
        ]
        let months = HomeMetrics.monthlySwings(activities, endingAt: utc("2026-11-20T00:00:00Z"), months: 3, calendar: calendar)
        XCTAssertEqual(months.map(\.swings), [50, 0, 80])
        XCTAssertEqual(months.map(\.practiceDays), [1, 0, 2])
        XCTAssertEqual(months.first?.month, utc("2026-09-01T00:00:00Z"))
    }

    func testLongestStreak() {
        let days: Set<Date> = Set(["2026-11-01", "2026-11-02", "2026-11-03", "2026-11-10", "2026-11-11"].map { utc("\($0)T00:00:00Z") })
        XCTAssertEqual(HomeMetrics.longestStreak(activeDays: days, calendar: calendar), 3)
        XCTAssertEqual(HomeMetrics.longestStreak(activeDays: [], calendar: calendar), 0)
    }

    func testHoleShotsDecodeAndRoundTrip() throws {
        let json = #"{"holeNumber":4,"par":4,"grossScore":5,"shots":[{"shotNumber":1,"club":"Driver","launchLie":"Tee","finalLie":"Fairway","total":221.5,"measurement":{"ballSpeed":63.2,"carry":205.1,"carrySide":-3.1,"distanceFromPin":118.2}},{"shotNumber":2,"club":"8Iron","finalLie":"Green","measurement":null}]}"#
        let hole = try JSONDecoder().decode(Scorecard.Hole.self, from: Data(json.utf8))
        XCTAssertEqual(hole.shots?.count, 2)
        XCTAssertEqual(hole.shots?.first?.measurement?.distanceFromPin, 118.2)
        XCTAssertNil(hole.shots?.last?.measurement)
        let again = try JSONDecoder().decode(Scorecard.Hole.self, from: JSONEncoder().encode(hole))
        XCTAssertEqual(again, hole)
    }

    func testHandicapHistoryDecodes() async throws {
        let transport = StubTransport([(200, #"{"data":{"me":{"hcp":{"playerHistory":{"items":[{"id":"h1","createdAt":"2026-11-20T10:00:00Z","hcpNew":14.2,"hcpOld":14.8,"scoreDifferential":12.1,"isInAvg":true}]}}}}}"#)])
        let provider = TokenProvider(
            refresher: PortalSessionClient(transport: transport, cookies: { [] }),
            store: InMemoryTokenStore(TokenSet(accessToken: "AT", expiresAt: .distantFuture))
        )
        let api = TrackManAPI(client: GraphQLClient(transport: transport, tokens: provider))
        let records = try await api.handicapHistory(skip: 0, take: 50)
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records[0].hcpNew, 14.2)
        XCTAssertEqual(records[0].date, utc("2026-11-20T10:00:00Z"))
        let body = try JSONSerialization.jsonObject(with: transport.recorded[0].httpBody!) as! [String: Any]
        XCTAssertEqual(body["operationName"] as? String, "HandicapHistory")
    }

    func testHandicapHistoryFallsBackWithoutPagingArguments() async throws {
        let rejected = #"{"errors":[{"message":"Unknown argument skip"}]}"#
        let ok = #"{"data":{"me":{"hcp":{"playerHistory":{"items":[{"id":"h1","createdAt":"2026-11-20T10:00:00Z","hcpNew":14.2}]}}}}}"#
        let transport = StubTransport([(200, rejected), (200, ok), (200, rejected)])
        let provider = TokenProvider(
            refresher: PortalSessionClient(transport: transport, cookies: { [] }),
            store: InMemoryTokenStore(TokenSet(accessToken: "AT", expiresAt: .distantFuture))
        )
        let api = TrackManAPI(client: GraphQLClient(transport: transport, tokens: provider))
        let first = try await api.handicapHistory(skip: 0, take: 50)
        XCTAssertEqual(first.map(\.id), ["h1"])
        let body = try JSONSerialization.jsonObject(with: transport.recorded[1].httpBody!) as! [String: Any]
        XCTAssertEqual(body["operationName"] as? String, "HandicapHistoryAll")
        let later = try await api.handicapHistory(skip: 50, take: 50)
        XCTAssertTrue(later.isEmpty)
    }
}
