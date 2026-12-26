import XCTest
@testable import TrackManKit

/// Checks "Where you lose strokes" end to end on made-up rounds whose answer
/// is known: every distance bin, from every lie, against every baseline, in
/// each way TrackMan reports a hole. See docs/testing.md.
///
/// `STROKES_SEED` and `STROKES_HOLES` change the random rounds, and
/// `STROKES_REPORT` names a file to write the bin-by-bin results to.
final class StrokesHarnessTests: XCTestCase {
    private typealias Oracle = StrokesOracle
    private typealias Bin = StrokesOracle.Bin

    private static let environment = ProcessInfo.processInfo.environment
    private let seed = environment["STROKES_SEED"].flatMap(UInt64.init) ?? 2026
    private let holeCount = max(environment["STROKES_HOLES"].flatMap(Int.init) ?? 540, 180)

    // MARK: Comparing

    /// Every bin, category and total in the app's report against the oracle.
    private func assertMatches(_ report: StrokesReport, _ holes: [TrueHole], _ context: String,
                               file: StaticString = #filePath, line: UInt = #line) {
        let answer = Oracle.answer(holes, handicap: report.baseline.handicap)
        let scale = 18 / Double(holes.count)
        guard report.holes == holes.count else {
            return XCTFail("\(context): followed \(report.holes) of \(holes.count) holes, left out \(report.skipped)", file: file, line: line)
        }
        // The card lists the bins that have shots, in the oracle's order.
        let listed = Oracle.bins.filter { answer.bins[$0] != nil }
        XCTAssertEqual(report.distances.map(\.id), listed.map { "\($0.category.rawValue) \($0.label)" }, context, file: file, line: line)
        for (gain, bin) in zip(report.distances, listed) {
            let truth = answer.bins[bin]!
            XCTAssertEqual(gain.shots, truth.shots, "\(context): shots, \(bin)", file: file, line: line)
            XCTAssertEqual(gain.strokes, truth.strokes, accuracy: 1e-6, "\(context): strokes, \(bin)", file: file, line: line)
            XCTAssertEqual(gain.per18, truth.strokes * scale, accuracy: 1e-6, "\(context): per 18, \(bin)", file: file, line: line)
            XCTAssertEqual(gain.perShot, truth.strokes / Double(truth.shots), accuracy: 1e-6, "\(context): per shot, \(bin)", file: file, line: line)
        }
        XCTAssertEqual(report.categories.map(\.category), StrokeCategory.allCases, context, file: file, line: line)
        for gain in report.categories {
            let truth = answer.category(gain.category)
            XCTAssertEqual(gain.shots, truth.shots, "\(context): shots, \(gain.category)", file: file, line: line)
            XCTAssertEqual(gain.strokes, truth.strokes, accuracy: 1e-6, "\(context): strokes, \(gain.category)", file: file, line: line)
            XCTAssertEqual(gain.per18, truth.strokes * scale, accuracy: 1e-6, "\(context): per 18, \(gain.category)", file: file, line: line)
        }
        XCTAssertEqual(report.penaltyStrokes, answer.penalties, "\(context): penalties", file: file, line: line)
        XCTAssertEqual(report.penaltiesPer18, -Double(answer.penalties) * scale, accuracy: 1e-6, "\(context): penalties per 18", file: file, line: line)
        XCTAssertEqual(report.totalPer18, answer.total * scale, accuracy: 1e-6, "\(context): total", file: file, line: line)
    }

    // MARK: Bins

    /// The card's rows are the bins this harness tests, in the same order, so
    /// a new or renamed bin can't go untested.
    func testEveryBinOnTheCardIsCovered() {
        for category in StrokeCategory.allCases {
            XCTAssertEqual(StrokesGained.distanceBands(category), Oracle.bins.filter { $0.category == category }.map(\.label))
        }
        let answer = Oracle.answer(SyntheticRounds.everyBin, handicap: -3)
        XCTAssertEqual(Set(answer.bins.keys), Set(Oracle.bins), "the tidy round should visit every bin")
    }

    /// One shot from each end of each bin and its middle, from every lie it
    /// can be played from, against every baseline, in every report format.
    func testOneShotFromEveryBinLieAndBaseline() {
        var checked = 0
        for bin in Oracle.bins {
            // Exactly on an edge, meters to yards can round either way, so
            // the ends are probed a hundredth of a yard or foot inside.
            let high = bin.high.isFinite ? bin.high - 0.01 : bin.low * 1.3
            for distance in [bin.low + 0.01, bin.middle / bin.unit, high] {
                let yards = distance * bin.unit
                for hole in Self.holes(playing: bin, from: yards) {
                    XCTAssertTrue(hole.strokes.contains { $0.yards == yards && Oracle.bin($0, par: hole.par) == bin }, "\(bin) \(yards)")
                    for format in ReportFormat.allCases {
                        for baseline in StrokesBaselineLevel.allCases {
                            let report = StrokesGained.analyze([[format.scorecard(hole)]], against: baseline)
                            let lies = hole.strokes.map(\.lie.rawValue).joined(separator: ">")
                            assertMatches(report, [hole], "\(bin) from \(yards) yd, \(lies), \(format), vs \(baseline)")
                            checked += 1
                        }
                    }
                }
            }
        }
        XCTAssertGreaterThan(checked, 2000)
    }

    /// Holes with a stroke from `yards`, one per lie it can be played from.
    private static func holes(playing bin: Bin, from yards: Double) -> [TrueHole] {
        let putts = [TrueStroke.putt(8), .putt(2)]
        let lies: [Lie] = [.fairway, .rough, .sand, .recovery, .fringe]
        switch bin.category {
        case .driving:
            return [4, 5].map { TrueHole(par: $0, strokes: [TrueStroke(.tee, yards), TrueStroke(.fairway, 120)] + putts) }
        case .approach:
            return lies.map { TrueHole(par: 5, strokes: [TrueStroke(.tee, yards + 230), TrueStroke($0, yards)] + putts) }
                + [TrueHole(par: 3, strokes: [TrueStroke(.tee, yards)] + putts)]
        case .shortGame:
            // Long enough to leave a putt, or chipped in from right by the hole.
            let after = yards > 4 ? putts : []
            return lies.map { TrueHole(par: 4, strokes: [TrueStroke(.tee, 390), TrueStroke(.fairway, 140), TrueStroke($0, yards)] + after) }
        case .putting:
            let green = [TrueStroke(.tee, 390), TrueStroke(.fairway, 140), TrueStroke(.green, yards)]
            return [TrueHole(par: 4, strokes: green)]
                + (yards > 1 ? [TrueHole(par: 4, strokes: green + [.putt(1.2)])] : [])
        }
    }

    /// The bins at their exact edges, where a shot belongs to the longer one.
    /// 50 yards on the nose is still short game.
    func testExactEdges() {
        for bin in Oracle.bins {
            let label = StrokesGained.distanceBand(bin.category, yards: bin.low * bin.unit)
            XCTAssertEqual(label, bin.label, "\(bin) at its low edge")
        }
        let fifty = TrueHole(par: 4, strokes: [TrueStroke(.tee, 390), TrueStroke(.fairway, 50)])
        XCTAssertEqual(Oracle.bin(fifty.strokes[1], par: 4).label, "30–50 yd")
        XCTAssertEqual(StrokeCategory.shortGameYards, 50)
    }

    // MARK: Planted leaks

    /// Duff shots from one bin and the card must blame that bin, for exactly
    /// the strokes thrown away, and leave the other sixteen alone.
    func testPlantedLeakIsFoundInItsBin() {
        let clean = SyntheticRounds.everyBin
        for format in ReportFormat.allCases {
            for baseline in StrokesBaselineLevel.allCases {
                let before = StrokesGained.analyze([format.scorecards(clean)], against: baseline)
                for bin in Oracle.bins {
                    let context = "\(bin), \(format), vs \(baseline)"
                    let holes = SyntheticRounds.duffing(bin, times: 12, in: clean)
                    let after = StrokesGained.analyze([format.scorecards(holes)], against: baseline)
                    assertMatches(after, holes, context)
                    for (old, new) in zip(before.distances, after.distances) {
                        let planted = new.category == bin.category && new.label == bin.label
                        XCTAssertEqual(new.strokes - old.strokes, planted ? -12 : 0, accuracy: 1e-6, "\(context): \(new.id)")
                        XCTAssertEqual(new.shots - old.shots, planted ? 12 : 0, "\(context): \(new.id)")
                    }
                    XCTAssertEqual(after.weakest?.category, bin.category, context)
                    XCTAssertEqual(after.distances(bin.category).min { $0.per18 < $1.per18 }?.label, bin.label, context)
                }
            }
        }
    }

    /// The round summary names a distance too, from bins of its own.
    func testRoundSummaryNamesThePlantedLeak() throws {
        let phrases = [
            "200+ yd": "200+ yards", "150–200 yd": "150 to 200 yards", "100–150 yd": "100 to 150 yards", "50–100 yd": "inside 100 yards",
            "30–50 yd": "20 to 50 yards", "20–30 yd": "20 to 50 yards", "10–20 yd": "inside 20 yards", "Under 10 yd": "inside 20 yards",
            "40+ ft": "20+ feet", "20–40 ft": "20+ feet", "10–20 ft": "10 to 20 feet", "5–10 ft": "5 to 10 feet", "Under 5 ft": "inside 5 feet",
        ]
        for bin in Oracle.bins {
            let holes = SyntheticRounds.duffing(bin, times: 12, in: SyntheticRounds.everyBin)
            let score = holes.map(\.score).reduce(0, +)
            let facts = RoundFacts(id: "r", date: Date(timeIntervalSince1970: 1_780_000_000), isCompleted: true, courseName: "Made up",
                                   holesPlayed: 18, grossScore: score, toPar: score - holes.map(\.par).reduce(0, +),
                                   greensInRegulation: nil, putts: nil, birdies: nil,
                                   holes: ReportFormat.groundDistance.scorecards(holes))
            let headline = try XCTUnwrap(RoundInsights.make(facts, baseline: [])).headline
            XCTAssertTrue(headline.hasPrefix(RoundInsights.noun(bin.category)), "\(bin): \(headline)")
            if bin.category != .driving {
                let phrase = try XCTUnwrap(phrases[bin.label])
                XCTAssertTrue(headline.hasSuffix("mostly from \(phrase)."), "\(bin): \(headline)")
            }
        }
    }

    // MARK: Random rounds

    /// Thousands of random strokes with duffs, chip-ins, water and unlisted
    /// drops, over many rounds at once.
    func testRandomRoundsMatchInEveryBin() {
        let holes = SyntheticRounds.random(holes: holeCount, seed: seed)
        XCTAssertEqual(Oracle.answer(holes, handicap: 0).bins.count, Oracle.bins.count, "every bin should come up")
        for format in ReportFormat.allCases {
            let failures = testRun?.failureCount ?? 0
            let rounds = stride(from: 0, to: holes.count, by: 18).map { format.scorecards(Array(holes[$0..<min($0 + 18, holes.count)])) }
            for baseline in StrokesBaselineLevel.allCases {
                let report = StrokesGained.analyze(rounds, against: baseline)
                XCTAssertEqual(report.rounds, rounds.count)
                assertMatches(report, holes, "seed \(seed), \(format), vs \(baseline)")
            }
            guard (testRun?.failureCount ?? 0) > failures else { continue }
            // Something is off: find the first hole that shows it.
            for (index, hole) in holes.enumerated() {
                assertMatches(StrokesGained.analyze([[format.scorecard(hole)]]), [hole], "seed \(seed), hole \(index), \(format), \(hole)")
                if (testRun?.failureCount ?? 0) > failures + 40 { return }
            }
        }
    }

    /// The handicap view: against a golfer of the handicap shown for a part of
    /// the game, the oracle has you gaining nothing there.
    func testHandicapsBreakEvenAgainstTheOracle() throws {
        let holes = SyntheticRounds.random(holes: holeCount, seed: seed)
        let handicaps = StrokesGained.analyze([ReportFormat.groundDistance.scorecards(holes)]).handicaps
        XCTAssertEqual(handicaps.categories.map(\.category), StrokeCategory.allCases)
        var checked = 0
        for part in handicaps.categories where part.handicap > -10 && part.handicap < 54 {
            let gained = Oracle.answer(holes, handicap: part.handicap).category(part.category).strokes
            XCTAssertEqual(gained, 0, accuracy: 1e-6, "seed \(seed), \(part.category) at \(part.handicap)")
            checked += 1
        }
        XCTAssertGreaterThan(checked, 0)
        let total = try XCTUnwrap(handicaps.total)
        if total > -10, total < 54 { XCTAssertEqual(Oracle.answer(holes, handicap: total).total, 0, accuracy: 1e-6, "seed \(seed)") }
    }

    // MARK: Less complete reports

    /// Out of bounds off the tee and hitting again: two drives, both in the
    /// hole length's bin, and one penalty.
    func testSecondBallOffTheTeeIsAnotherDrive() {
        let hole = TrueHole(par: 4, strokes: [TrueStroke(.tee, 400, trouble: .water, went: 230), TrueStroke(.tee, 400),
                                              TrueStroke(.fairway, 160), .putt(12), .putt(2)])
        let report = StrokesGained.analyze([[ReportFormat.groundDistance.scorecard(hole)]])
        assertMatches(report, [hole], "re-tee")
        XCTAssertEqual(report.distances(.driving).map(\.shots), [2])
    }

    /// A drop plays like rough whether the next shot's lie says so, names the
    /// penalty area, or is missing.
    func testDropPlaysLikeRoughHoweverItIsNamed() {
        for bin in Oracle.bins where bin.category == .approach || bin.category == .shortGame {
            let hole = TrueHole(par: 5, strokes: [TrueStroke(.tee, 520), TrueStroke(.fairway, 290, trouble: .water),
                                                  TrueStroke(.rough, bin.middle), .putt(3)])
            for name in ["Semirough", "Penalty area", nil] {
                for format in ReportFormat.allCases {
                    let card = format.scorecard(hole)
                    var shots = card.shots!
                    let drop = shots[2]
                    shots[2] = Scorecard.HoleShot(shotNumber: drop.shotNumber, club: drop.club, launchLie: name, finalLie: drop.finalLie,
                                                  total: drop.total, measurement: drop.measurement)
                    let reported = Scorecard.Hole(holeNumber: 1, par: card.par, distance: card.distance,
                                                  grossScore: card.grossScore, putts: card.putts, shots: shots)
                    assertMatches(StrokesGained.analyze([[reported]]), [hole], "\(bin), \(format), dropped in \(name ?? "nothing")")
                }
            }
        }
    }

    /// With TrackMan's shot positions there's nothing to estimate: golf that
    /// misses sideways and runs past matches exactly, in every bin.
    func testPositionsMakeSidewaysMissesExact() {
        let holes = SyntheticRounds.wild(holes: holeCount, seed: seed)
        for baseline in StrokesBaselineLevel.allCases {
            let report = StrokesGained.analyze([ReportFormat.positions.scorecards(holes)], against: baseline)
            assertMatches(report, holes, "seed \(seed), vs \(baseline)")
            XCTAssertEqual(report.measuredHoles, holes.count)
        }
    }

    /// Positions that are missing, blank or don't fit the shots are ignored,
    /// and the hole reads as it would without them.
    func testBadPositionsFallBackToTheEstimate() {
        let holes = SyntheticRounds.wild(holes: 180, seed: seed)
        let estimate = StrokesGained.analyze([ReportFormat.groundDistance.scorecards(holes)])
        XCTAssertEqual(estimate.measuredHoles, 0)
        let zero = Scorecard.Position(x: 0, y: 0, z: 0)
        typealias Break = (Scorecard.Position?) -> Scorecard.Position?
        let breaks: [(String, Break)] = [
            ("missing", { _ in nil }), ("blank", { _ in .init(x: nil, y: nil, z: nil) }), ("zeros", { _ in zero }),
            ("in feet", { $0.map { .init(x: $0.x! * 3.28, y: $0.y! * 3.28, z: $0.z! * 3.28) } }),
        ]
        for (name, change) in breaks {
            let cards = ReportFormat.positions.scorecards(holes).map { hole in
                Scorecard.Hole(holeNumber: hole.holeNumber, par: hole.par, distance: hole.distance, grossScore: hole.grossScore, putts: hole.putts,
                               shots: hole.shots!.map {
                                   .init(shotNumber: $0.shotNumber, club: $0.club, launchLie: $0.launchLie, finalLie: $0.finalLie, total: $0.total,
                                         launchPosition: change($0.launchPosition), finalPosition: change($0.finalPosition), measurement: $0.measurement)
                               }, pinPosition: change(hole.pinPosition))
            }
            XCTAssertEqual(StrokesGained.analyze([cards]), estimate, name)
        }
    }

    /// A ball that finishes in a pond is dropped somewhere else: the next shot
    /// counts from the drop, not from the water.
    func testDropIsMeasuredFromWhereItWasPlayed() {
        let hole = TrueHole(par: 4, strokes: [TrueStroke(.tee, 400), TrueStroke(.fairway, 160, trouble: .water, went: 150),
                                              TrueStroke(.rough, 60), .putt(9), .putt(2)])
        let card = ReportFormat.positions.scorecard(hole)
        var shots = card.shots!
        let wet = shots[1], start = wet.launchPosition!
        shots[1] = .init(shotNumber: 2, club: wet.club, launchLie: wet.launchLie, finalLie: "Water", total: wet.total, launchPosition: start,
                         finalPosition: .init(x: start.x, y: start.y, z: start.z! + wet.total!), measurement: wet.measurement)
        let report = StrokesGained.analyze([[Scorecard.Hole(holeNumber: 1, par: 4, distance: card.distance, grossScore: card.grossScore,
                                                             putts: card.putts, shots: shots, pinPosition: card.pinPosition)]])
        XCTAssertEqual(report.measuredHoles, 1)
        assertMatches(report, [hole], "drop")
    }

    /// Real shots miss sideways and run past, and GPS-tracked rounds only say
    /// how far each ball went, so where a shot started is an estimate that
    /// comes out a little long. Every hole must still be read, with the total
    /// and the number of shots exact. How the strokes split between the parts
    /// of the game is only close: this holds the error where it is today
    /// (drives read about a stroke worse per 18 than they were, putts about a
    /// stroke better), so a change that makes it worse shows up.
    func testSidewaysMissesStayClose() {
        let holes = SyntheticRounds.wild(holes: max(holeCount, 1800), seed: seed)
        let report = StrokesGained.analyze([ReportFormat.groundDistance.scorecards(holes)])
        let answer = Oracle.answer(holes, handicap: report.baseline.handicap)
        XCTAssertEqual(report.holes, holes.count, "\(report.skipped)")
        XCTAssertEqual(report.totalPer18, answer.total * 18 / Double(holes.count), accuracy: 1e-6)
        XCTAssertEqual(report.categories.map(\.shots).reduce(0, +), holes.map(\.strokes.count).reduce(0, +))
        for gain in report.categories {
            XCTAssertEqual(gain.per18, answer.category(gain.category).strokes * 18 / Double(holes.count), accuracy: 1.75, "seed \(seed), \(gain.category)")
        }
    }

    /// Putts kept as a count, not tracked: their lengths after the first are
    /// unknown, so all the putting on a hole goes to the first putt's bin.
    func testCountedPuttsGoToTheFirstPuttsBin() throws {
        for bin in Oracle.bins where bin.category == .putting {
            for count in 1...3 {
                let first = TrueStroke(.green, bin.middle)
                let hole = TrueHole(par: 4, strokes: [TrueStroke(.tee, 390), TrueStroke(.fairway, 140), first]
                                    + Array(repeating: .putt(1), count: count - 1))
                let full = ReportFormat.pinAtFinish.scorecard(hole)
                let counted = Scorecard.Hole(holeNumber: 1, par: 4, distance: full.distance, grossScore: full.grossScore,
                                             putts: count, shots: Array(full.shots!.prefix(2)))
                let report = StrokesGained.analyze([[counted]])
                XCTAssertEqual(report.holes, 1, "\(report.skipped)")
                XCTAssertEqual(report.distances(.putting).map(\.label), [bin.label])
                let gain = try XCTUnwrap(report.distances(.putting).first)
                XCTAssertEqual(gain.strokes, Oracle.expected(first, par: 4, handicap: -3) - Double(count), accuracy: 1e-6, "\(bin), \(count) putts")
            }
        }
    }

    // MARK: Report

    /// Writes the results bin by bin, as Markdown for the Action's summary.
    func testWriteReport() throws {
        guard let path = Self.environment["STROKES_REPORT"], !path.isEmpty else { throw XCTSkip("STROKES_REPORT isn't set") }
        let format = ReportFormat.groundDistance
        let holes = SyntheticRounds.random(holes: holeCount, seed: seed)
        let report = StrokesGained.analyze([format.scorecards(holes)])
        let answer = Oracle.answer(holes, handicap: report.baseline.handicap)
        let clean = SyntheticRounds.everyBin
        let before = StrokesGained.analyze([format.scorecards(clean)])
        func find(_ bin: Bin, in report: StrokesReport) -> DistanceGain? {
            report.distances.first { $0.category == bin.category && $0.label == bin.label }
        }
        func number(_ value: Double?) -> String { value.map { String(format: "%+.3f", $0) } ?? "missing" }
        var lines = [
            "## Strokes gained, bin by bin", "",
            "\(holes.count) random holes (seed \(seed)), against a tour pro. *Expected* is worked out separately from the app. "
                + "*Planted* is what the app shows after 12 shots from that bin are duffed, which should cost exactly 12 strokes there.", "",
            "| Part | From | Shots | Expected | App | Planted | |", "| --- | --- | ---: | ---: | ---: | ---: | --- |",
        ]
        for bin in Oracle.bins {
            let truth = answer.bins[bin] ?? .init()
            let app = find(bin, in: report)
            let after = StrokesGained.analyze([format.scorecards(SyntheticRounds.duffing(bin, times: 12, in: clean))])
            let planted = find(bin, in: after).flatMap { new in find(bin, in: before).map { new.strokes - $0.strokes } }
            let good = app.map { $0.shots == truth.shots && abs($0.strokes - truth.strokes) < 1e-6 } == true
                && planted.map { abs($0 + 12) < 1e-6 } == true
            lines.append("| \(bin.category.title) | \(bin.label) | \(truth.shots) | \(number(truth.strokes)) | \(number(app?.strokes)) | \(number(planted)) | \(good ? "✅" : "❌") |")
        }
        // The same sums on golf that misses sideways, which GPS can't see.
        let wild = SyntheticRounds.wild(holes: max(holeCount, 1800), seed: seed)
        let wildReport = StrokesGained.analyze([format.scorecards(wild)])
        let placed = StrokesGained.analyze([ReportFormat.positions.scorecards(wild)])
        let wildAnswer = Oracle.answer(wild, handicap: wildReport.baseline.handicap)
        let scale = 18 / Double(wild.count)
        lines += [
            "", "### With shots that miss sideways", "",
            "Per 18 holes. With TrackMan's shot positions the app should match the truth. Without them it only knows how far each ball "
                + "went, not which way, so starting distances are estimates and some shots land in a neighbouring bin.", "",
            "| Part | From | Shots, true | With positions | Without | Strokes, true | With positions | Without |",
            "| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |",
        ]
        func row(_ part: String, _ from: String, _ all: [Oracle.Tally]) -> String {
            let cells = all.map { String(format: "%.1f", Double($0.shots) * scale) } + all.map { String(format: "%+.2f", $0.strokes * scale) }
            return "| \(part) | \(from) | " + cells.joined(separator: " | ") + " |"
        }
        for category in StrokeCategory.allCases {
            let whole = [placed, wildReport].map { report -> Oracle.Tally in
                let gain = report.categories.first { $0.category == category }
                return .init(strokes: gain?.strokes ?? 0, shots: gain?.shots ?? 0)
            }
            lines.append(row("**\(category.title)**", "all", [wildAnswer.category(category)] + whole))
            for bin in Oracle.bins where bin.category == category {
                let apps = [placed, wildReport].map { report -> Oracle.Tally in
                    let gain = find(bin, in: report)
                    return .init(strokes: gain?.strokes ?? 0, shots: gain?.shots ?? 0)
                }
                lines.append(row("", bin.label, [wildAnswer.bins[bin] ?? .init()] + apps))
            }
        }
        try (lines.joined(separator: "\n") + "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }
}
