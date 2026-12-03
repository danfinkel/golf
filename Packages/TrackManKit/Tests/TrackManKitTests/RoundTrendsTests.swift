import XCTest
@testable import TrackManKit

final class RoundTrendsTests: XCTestCase {
    private let day = 86_400.0

    private func round(_ n: Int, toPar: Int, fir: Int, gir: Int, putts: Int, holes: Int = 18) -> RoundInput {
        RoundInput(id: "r\(n)", date: Date(timeIntervalSince1970: Double(n) * day), holesPlayed: holes, toPar: toPar,
                   fairwaysHit: fir, fairwaysMissed: 14 - fir, greensInRegulation: gir, putts: putts, holes: [])
    }

    func testPerRoundValuesScaleToEighteen() throws {
        let nine = round(1, toPar: 6, fir: 4, gir: 3, putts: 16, holes: 9)
        XCTAssertEqual(try XCTUnwrap(RoundTrends.value(.score, nine)).value, 12, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(RoundTrends.value(.putts, nine)).value, 32, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(RoundTrends.value(.greens, nine)).value, 3.0 / 9, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(RoundTrends.value(.fairways, nine)).value, 4.0 / 14, accuracy: 0.001)
    }

    func testTrendDirectionAndRollingAverage() throws {
        let rounds = (1...6).map { round($0, toPar: 20 - $0, fir: 5 + $0, gir: 4, putts: 34) }
        let report = RoundTrends.analyze(rounds: rounds, handicap: [], before: nil)
        XCTAssertEqual(report.rounds, 6)

        let score = try XCTUnwrap(report.trend(.score))
        XCTAssertEqual(score.points.count, 6)
        XCTAssertEqual(score.early!, 18, accuracy: 0.001) // 19, 18, 17
        XCTAssertEqual(score.late!, 15, accuracy: 0.001) // 16, 15, 14
        XCTAssertEqual(score.direction, .better)
        XCTAssertEqual(score.points[5].rolling, (18.0 + 17 + 16 + 15 + 14) / 5, accuracy: 0.001)

        XCTAssertEqual(try XCTUnwrap(report.trend(.fairways)).direction, .better)
        XCTAssertEqual(try XCTUnwrap(report.trend(.greens)).direction, .steady)
        XCTAssertEqual(try XCTUnwrap(report.trend(.putts)).direction, .steady)
    }

    func testTooFewRoundsHasNoDirection() {
        let rounds = (1...3).map { round($0, toPar: 15, fir: 7, gir: 5, putts: 33) }
        let report = RoundTrends.analyze(rounds: rounds, handicap: [], before: nil)
        XCTAssertEqual(report.trend(.score)?.direction, .unknown)
        XCTAssertEqual(report.story.headline, "Not enough rounds yet")
    }

    func testHandicapDropNamesTheDrivers() {
        // Greens climb and putts fall while the handicap drops 2.4.
        let rounds = (1...8).map { n in round(n, toPar: n <= 4 ? 18 : 13, fir: 7, gir: n <= 4 ? 4 : 8, putts: n <= 4 ? 35 : 32) }
        let history = [(date: Date(timeIntervalSince1970: 2 * day), value: 14.0),
                       (date: Date(timeIntervalSince1970: 8 * day), value: 11.6)]
        let story = RoundTrends.analyze(rounds: rounds, handicap: history, before: 14.0).story
        XCTAssertEqual(story.verdict, .improved)
        XCTAssertEqual(story.handicapChange!, -2.4, accuracy: 0.001)
        XCTAssertFalse(story.usesStrokesGained)
        XCTAssertEqual(story.headline, "Handicap is coming down")
        XCTAssertTrue(story.body.contains("greens in regulation up"), story.body)
        XCTAssertTrue(story.body.contains("putts down"), story.body)
    }

    func testSteadyHandicapWithOffsettingParts() {
        // Fairways improve, greens slip, handicap holds.
        let rounds = (1...8).map { n in round(n, toPar: 16, fir: n <= 4 ? 5 : 9, gir: n <= 4 ? 8 : 5, putts: 33) }
        let history = [(date: Date(timeIntervalSince1970: 3 * day), value: 12.0),
                       (date: Date(timeIntervalSince1970: 7 * day), value: 12.3)]
        let story = RoundTrends.analyze(rounds: rounds, handicap: history, before: nil).story
        XCTAssertEqual(story.verdict, .steady)
        XCTAssertEqual(story.headline, "Steady, but things are moving")
        XCTAssertTrue(story.body.contains("fairways up"), story.body)
        XCTAssertTrue(story.body.contains("greens in regulation down"), story.body)
    }

    func testSteadyAcrossTheBoard() {
        let rounds = (1...6).map { round($0, toPar: 14, fir: 7, gir: 6, putts: 33) }
        let story = RoundTrends.analyze(rounds: rounds, handicap: [], before: 10.0).story
        XCTAssertEqual(story.verdict, .steady)
        XCTAssertEqual(story.headline, "Steady across the board")
        XCTAssertEqual(story.startHandicap, 10.0)
        XCTAssertEqual(story.endHandicap, 10.0)
    }

    func testNoHandicapFallsBackToScoring() {
        let rounds = (1...6).map { round($0, toPar: $0 <= 3 ? 20 : 12, fir: 7, gir: 6, putts: 33) }
        let story = RoundTrends.analyze(rounds: rounds, handicap: [], before: nil).story
        XCTAssertEqual(story.verdict, .improved)
        XCTAssertNil(story.handicapChange)
        XCTAssertTrue(story.body.contains("compares scoring instead"), story.body)
    }

    func testStrokesGainedComponentsWhenTracked() {
        let m = 1 / Units.yardsPerMeter
        func hole(_ n: Int, approachLeftFeet: Double) -> Scorecard.Hole {
            Scorecard.Hole(holeNumber: n, par: 4, distance: 400 * m, grossScore: 4, putts: 2, greenInRegulation: true,
                           shots: [.init(shotNumber: 1, club: nil, launchLie: "Tee", finalLie: "Fairway", measurement: .init(distanceFromPin: 150 * m)),
                                   .init(shotNumber: 2, club: nil, launchLie: "Fairway", finalLie: "Green", measurement: .init(distanceFromPin: approachLeftFeet / 3 * m))])
        }
        let rounds = (1...4).map { n in
            RoundInput(id: "r\(n)", date: Date(timeIntervalSince1970: Double(n) * day), holesPlayed: 18, toPar: 0,
                       fairwaysHit: 14, fairwaysMissed: 0, greensInRegulation: 18, putts: 36,
                       holes: (1...18).map { hole($0, approachLeftFeet: n <= 2 ? 60 : 10) })
        }
        let story = RoundTrends.analyze(rounds: rounds, handicap: [], before: nil).story
        XCTAssertTrue(story.usesStrokesGained)
        let approach = story.components.first { $0.label == "Approach" }
        let putting = story.components.first { $0.label == "Putting" }
        XCTAssertGreaterThan(approach?.gain ?? 0, 0, "closer approaches gain strokes")
        XCTAssertLessThan(putting?.gain ?? 0, 0, "same putts from closer lose strokes")
        XCTAssertEqual(story.headline, "Steady, but things are moving")
    }
}
