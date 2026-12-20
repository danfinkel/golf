import XCTest
@testable import TrackManKit

final class StrokesGainedTests: XCTestCase {
    private let m = 1 / Units.yardsPerMeter // meters per yard

    private func shot(_ n: Int, from: String, to: String, leftYards: Double) -> Scorecard.HoleShot {
        Scorecard.HoleShot(shotNumber: n, club: nil, launchLie: from, finalLie: to,
                           measurement: .init(distanceFromPin: leftYards * m))
    }

    func testLieNames() {
        XCTAssertEqual(Lie(trackMan: "Tee"), .tee)
        XCTAssertEqual(Lie(trackMan: "Fairway"), .fairway)
        XCTAssertEqual(Lie(trackMan: "Green"), .green)
        XCTAssertEqual(Lie(trackMan: "GreenFringe"), .fringe)
        XCTAssertEqual(Lie(trackMan: "Bunker"), .sand)
        XCTAssertEqual(Lie(trackMan: "Rough"), .rough)
        XCTAssertEqual(Lie(trackMan: "Water"), .penalty)
        XCTAssertNil(Lie(trackMan: ""))
    }

    func testBaselineInterpolates() {
        XCTAssertEqual(StrokesBaseline.expected(.tee, yards: 400), 3.99, accuracy: 0.001)
        XCTAssertEqual(StrokesBaseline.expected(.fairway, yards: 150), 2.945, accuracy: 0.001)
        XCTAssertEqual(StrokesBaseline.expected(.green, yards: 10.0 / 3), 1.61, accuracy: 0.001)
    }

    /// A par 4 of 400 yards: drive to 150 fairway, approach to 20 ft, two putts.
    func testParFourWithEnteredPutts() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 4, putts: 2,
                                  greenInRegulation: true,
                                  shots: [shot(1, from: "Tee", to: "Fairway", leftYards: 150),
                                          shot(2, from: "Fairway", to: "Green", leftYards: 20.0 / 3)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 1)
        let gains = Dictionary(uniqueKeysWithValues: report.categories.map { ($0.category, $0.strokes) })
        XCTAssertEqual(gains[.driving]!, 3.99 - 2.945 - 1, accuracy: 0.001)
        XCTAssertEqual(gains[.approach]!, 2.945 - 1.87 - 1, accuracy: 0.001)
        XCTAssertEqual(gains[.putting]!, 1.87 - 2, accuracy: 0.001)
        XCTAssertEqual(report.penaltiesPer18, 0)
        XCTAssertEqual(report.putting.first?.label, "20–40 ft")
        // The approach starts exactly 150 yd out, the lower edge of the 150–200 band.
        XCTAssertEqual(report.proximity.first?.label, "150–200 yd")
    }

    /// Putts tracked as shots, ending in the cup, plus a chip from 30 yards.
    /// Each stroke lands in the range it started from: the 400 yard drive,
    /// the 150 yard approach (lower edge of 150–200) and the 20 foot putts.
    func testDistanceRanges() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 4, putts: 2,
                                  greenInRegulation: true,
                                  shots: [shot(1, from: "Tee", to: "Fairway", leftYards: 150),
                                          shot(2, from: "Fairway", to: "Green", leftYards: 20.0 / 3)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.distances(.driving).map(\.label), ["350–425 yd"])
        XCTAssertEqual(report.distances(.approach).map(\.label), ["150–200 yd"])
        XCTAssertEqual(report.distances(.putting).map(\.label), ["20–40 ft"])
        XCTAssertTrue(report.distances(.shortGame).isEmpty)
        let approach = report.distances(.approach)[0]
        XCTAssertEqual(approach.shots, 1)
        XCTAssertEqual(approach.strokes, 2.945 - 1.87 - 1, accuracy: 0.001)
        XCTAssertEqual(approach.perShot, approach.strokes, accuracy: 1e-12)
        XCTAssertEqual(approach.per18, approach.strokes * 18, accuracy: 1e-9)
        assertAddsUp(report)
    }

    func testTrackedPuttsAndShortGame() {
        let hole = Scorecard.Hole(holeNumber: 2, par: 4, distance: 380 * m, grossScore: 5, putts: 2,
                                  greenInRegulation: false,
                                  shots: [shot(1, from: "Tee", to: "Rough", leftYards: 170),
                                          shot(2, from: "Rough", to: "Rough", leftYards: 30),
                                          shot(3, from: "Rough", to: "Green", leftYards: 2),
                                          shot(4, from: "Green", to: "Green", leftYards: 0.3),
                                          shot(5, from: "Green", to: "Hole", leftYards: 0)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 1)
        let shots = Dictionary(uniqueKeysWithValues: report.categories.map { ($0.category, $0.shots) })
        XCTAssertEqual(shots[.driving], 1)
        XCTAssertEqual(shots[.approach], 1)
        XCTAssertEqual(shots[.shortGame], 1)
        XCTAssertEqual(shots[.putting], 2)
        XCTAssertEqual(report.penaltiesPer18, 0)
        XCTAssertEqual(report.scrambleChances, 1)
        XCTAssertEqual(report.scrambles, 0)
    }

    func testStartingDistanceConvention() {
        // distanceFromPin given as the start of each shot: 400, 150, then putts entered.
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 4, putts: 2,
                                  shots: [shot(1, from: "Tee", to: "Fairway", leftYards: 400),
                                          shot(2, from: "Fairway", to: "Green", leftYards: 150)])
        let steps = StrokesGained.steps(for: hole)
        // The finish of the last shot is unknown, so the hole can't be scored.
        XCTAssertNil(steps)
    }

    func testSkipsHolesWithoutShots() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 3, distance: 150 * m, grossScore: 3, putts: 3, greenInRegulation: true)
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 0)
        XCTAssertEqual(report.threePutts, 1)
        XCTAssertEqual(report.parTypes.first?.averageToPar, 0)
    }

    /// Putts tracked until a conceded (gimme) putt: the score holds the last stroke.
    func testGimmeAfterTrackedPutt() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 4, putts: 2,
                                  greenInRegulation: true,
                                  shots: [shot(1, from: "Tee", to: "Fairway", leftYards: 150),
                                          shot(2, from: "Fairway", to: "Green", leftYards: 20.0 / 3),
                                          shot(3, from: "Green", to: "Green", leftYards: 2.0 / 3)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 1)
        let gains = Dictionary(uniqueKeysWithValues: report.categories.map { ($0.category, $0.strokes) })
        XCTAssertEqual(gains[.putting]!, 1.87 - 2, accuracy: 0.001)
        XCTAssertEqual(report.penaltiesPer18, 0)
        XCTAssertEqual(report.putting.first?.label, "20–40 ft")
    }

    /// A shot with no final lie takes the next shot's launch lie.
    func testMissingFinalLieUsesNextLaunchLie() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 4, putts: 2,
                                  shots: [shot(1, from: "Tee", to: "", leftYards: 150),
                                          shot(2, from: "Fairway", to: "Green", leftYards: 20.0 / 3)])
        XCTAssertEqual(StrokesGained.analyze([[hole]]).holes, 1)
    }

    /// Water off the tee: the drive is charged for the distance, the penalty
    /// stroke goes to penalties, and the hole still adds up.
    func testPenaltyStrokeAddsUp() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 4,
                                  shots: [shot(1, from: "Tee", to: "Water", leftYards: 200),
                                          shot(2, from: "Rough", to: "Green", leftYards: 20.0 / 3),
                                          shot(3, from: "Green", to: "Hole", leftYards: 0)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 1)
        let gains = Dictionary(uniqueKeysWithValues: report.categories.map { ($0.category, $0.strokes) })
        XCTAssertEqual(gains[.driving]!, 3.99 - 3.42 - 1, accuracy: 0.001)
        XCTAssertEqual(report.penaltyStrokes, 1)
        XCTAssertEqual(report.penaltiesPer18, -18, accuracy: 0.001)
        assertAddsUp(report)
    }

    /// A holed-out list that is shorter than the score is missing shots; it
    /// is left out instead of turning the gap into "penalties".
    func testSkipsHolesWithMissingShots() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 6,
                                  shots: [shot(1, from: "Tee", to: "Fairway", leftYards: 150),
                                          shot(2, from: "Fairway", to: "Green", leftYards: 20.0 / 3),
                                          shot(3, from: "Green", to: "Hole", leftYards: 0)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 0)
        XCTAssertEqual(report.holesWithShots, 1)
    }

    private func tracked(_ n: Int, club: String? = nil, from: String?, to: String?, pin: Double?, total: Double?) -> Scorecard.HoleShot {
        Scorecard.HoleShot(shotNumber: n, club: club, launchLie: from, finalLie: to,
                           measurement: .init(total: total.map { $0 * m }, distanceFromPin: pin.map { $0 * m }))
    }

    func testEnumStyleLieNames() {
        XCTAssertEqual(Lie(trackMan: "LIGHT_ROUGH"), .rough)
        XCTAssertEqual(Lie(trackMan: "FIRST_CUT"), .rough)
        XCTAssertEqual(Lie(trackMan: "FAIRWAY"), .fairway)
        XCTAssertEqual(Lie(trackMan: "GREEN_FRINGE"), .fringe)
        XCTAssertEqual(Lie(trackMan: "OUT_OF_BOUNDS"), .penalty)
        XCTAssertTrue(Lie.isHoled("IN_HOLE"))
    }

    /// Every stroke tracked, distanceFromPin given where each shot started,
    /// and a tee 20% off the scorecard length: the travel distances show
    /// which reading is right, and the last stroke is holed by the score.
    func testStartConventionFoundFromTravel() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 4, putts: 2,
                                  shots: [tracked(1, from: "Tee", to: "Fairway", pin: 330, total: 200),
                                          tracked(2, from: "Fairway", to: "Green", pin: 130, total: 125),
                                          tracked(3, from: "Green", to: "Green", pin: 5, total: 4.5),
                                          tracked(4, from: "Green", to: "Green", pin: 0.5, total: 0.5)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 1, "\(report.skipped)")
        let shots = Dictionary(uniqueKeysWithValues: report.categories.map { ($0.category, $0.shots) })
        XCTAssertEqual(shots[.putting], 2)
        XCTAssertEqual(shots[.driving], 1)
        XCTAssertEqual(shots[.approach], 1)
    }

    func testPinDistanceReadingsChosenByFit() {
        // Finish convention: 400 -> 150 (250 travelled) -> 10 (140 travelled).
        let finish = [tracked(1, from: nil, to: nil, pin: 150, total: 250), tracked(2, from: nil, to: nil, pin: 10, total: 140),
                      tracked(3, from: nil, to: nil, pin: 0, total: 10)]
        XCTAssertEqual(PinDistances.finishes(finish, holeMeters: 400 * m).map { $0.map { ($0 / m).rounded() } }, [150, 10, 0])
        // Start convention for the same hole.
        let start = [tracked(1, from: nil, to: nil, pin: 400, total: 250), tracked(2, from: nil, to: nil, pin: 150, total: 140),
                     tracked(3, from: nil, to: nil, pin: 10, total: 10)]
        XCTAssertEqual(PinDistances.finishes(start, holeMeters: 400 * m).map { $0.map { ($0 / m).rounded() } }, [150, 10, nil])
    }

    /// No lies at all: a putter means the green, and the hole is still read.
    func testPutterStandsInForMissingLies() {
        let hole = Scorecard.Hole(holeNumber: 5, par: 3, distance: 160 * m, grossScore: 3,
                                  shots: [tracked(1, club: "7Iron", from: nil, to: nil, pin: 8, total: 155),
                                          tracked(2, club: "Putter", from: nil, to: nil, pin: 1, total: 7),
                                          tracked(3, club: "Putter", from: nil, to: nil, pin: 0, total: 1)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 1, "\(report.skipped)")
        XCTAssertEqual(report.categories.first { $0.category == .putting }?.shots, 2)
    }

    /// A hole that can't be followed says why.
    func testSkipReasonIsReported() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 5,
                                  shots: [tracked(1, from: "Tee", to: "Moon", pin: nil, total: nil),
                                          tracked(2, from: "Moon", to: "Green", pin: 5, total: nil)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 0)
        XCTAssertEqual(report.skipped.first?.reason, .missingDistance)
        XCTAssertEqual(report.unknownLies, ["Moon"])
    }

    // MARK: Penalties

    /// The categories plus penalties are the whole score against the baseline.
    private func assertAddsUp(_ report: StrokesReport, file: StaticString = #filePath, line: UInt = #line) {
        let explained = report.categories.map(\.per18).reduce(0, +) + report.penaltiesPer18
        XCTAssertEqual(explained, report.totalPer18, accuracy: 1e-9, "categories + penalties", file: file, line: line)
        XCTAssertLessThanOrEqual(report.penaltiesPer18, 0, file: file, line: line)
        XCTAssertFalse(report.totalPer18.isNaN || report.penaltiesPer18.isNaN, file: file, line: line)
        // Each part's distance ranges add up to the part.
        for gain in report.categories {
            let ranges = report.distances(gain.category)
            XCTAssertEqual(ranges.map(\.strokes).reduce(0, +), gain.strokes, accuracy: 1e-9, "\(gain.category) ranges", file: file, line: line)
            XCTAssertEqual(ranges.map(\.shots).reduce(0, +), gain.shots, "\(gain.category) range shots", file: file, line: line)
        }
    }

    /// The bug behind "nonsense" penalties: a shot's final lie and the next
    /// shot's launch lie disagree (fairway vs first cut), and the difference
    /// in baseline used to show up as penalty strokes on a clean hole.
    func testNoPenaltiesWhenLiesDisagree() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 4, putts: 2,
                                  shots: [shot(1, from: "Tee", to: "Fairway", leftYards: 150),
                                          shot(2, from: "Rough", to: "Fringe", leftYards: 20.0 / 3),
                                          shot(3, from: "Green", to: "Green", leftYards: 1.0 / 3),
                                          shot(4, from: "Green", to: "Hole", leftYards: 0)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 1)
        XCTAssertEqual(report.penaltyStrokes, 0)
        XCTAssertEqual(report.penaltiesPer18, 0)
        assertAddsUp(report)
        // The approach is played from where the next shot says it is: rough.
        let gains = Dictionary(uniqueKeysWithValues: report.categories.map { ($0.category, $0.strokes) })
        XCTAssertEqual(gains[.driving]!, 3.99 - 3.19 - 1, accuracy: 0.001)
    }

    /// Putts entered as a count after an approach that finished on the
    /// fringe: no penalty either.
    func testNoPenaltiesWithEnteredPuttsFromFringe() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 380 * m, grossScore: 5, putts: 2,
                                  shots: [shot(1, from: "Tee", to: "Rough", leftYards: 160),
                                          shot(2, from: "Rough", to: "Fringe", leftYards: 8),
                                          shot(3, from: "Fringe", to: "Green", leftYards: 2)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 1, "\(report.skipped)")
        XCTAssertEqual(report.penaltyStrokes, 0)
        assertAddsUp(report)
    }

    /// Tracked shots one short of the score, holed out: a drop TrackMan
    /// didn't list, counted as one penalty stroke.
    func testUnlistedDropIsOnePenalty() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 5,
                                  shots: [shot(1, from: "Tee", to: "Rough", leftYards: 150),
                                          shot(2, from: "Rough", to: "Green", leftYards: 20.0 / 3),
                                          shot(3, from: "Green", to: "Green", leftYards: 1.0 / 3),
                                          shot(4, from: "Green", to: "Hole", leftYards: 0)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 1)
        XCTAssertEqual(report.penaltyStrokes, 1)
        XCTAssertEqual(report.penaltiesPer18, -18, accuracy: 0.001)
        assertAddsUp(report)
    }

    /// A drop listed as a "penalty" launch lie is played like rough, and the
    /// stroke is counted once.
    func testPenaltyLaunchLieCountedOnce() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 5,
                                  shots: [shot(1, from: "Tee", to: "Water", leftYards: 180),
                                          shot(2, from: "Penalty area", to: "Green", leftYards: 10.0 / 3),
                                          shot(3, from: "Green", to: "Green", leftYards: 1.0 / 3),
                                          shot(4, from: "Green", to: "Hole", leftYards: 0)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 1)
        XCTAssertEqual(report.penaltyStrokes, 1)
        let gains = Dictionary(uniqueKeysWithValues: report.categories.map { ($0.category, $0.strokes) })
        XCTAssertEqual(gains[.approach]!, 3.31 - 1.61 - 1, accuracy: 0.001)
        assertAddsUp(report)
    }

    /// Over 9 holes the card shows totals: penalties are minus the count.
    func testPenaltiesScalePerEighteen() {
        let clean = Scorecard.Hole(holeNumber: 1, par: 3, distance: 150 * m, grossScore: 3,
                                   shots: [shot(1, from: "Tee", to: "Green", leftYards: 10.0 / 3),
                                           shot(2, from: "Green", to: "Green", leftYards: 1.0 / 3),
                                           shot(3, from: "Green", to: "Hole", leftYards: 0)])
        let wet = Scorecard.Hole(holeNumber: 2, par: 3, distance: 150 * m, grossScore: 4,
                                 shots: [shot(1, from: "Tee", to: "Water", leftYards: 20),
                                         shot(2, from: "Rough", to: "Green", leftYards: 1.0 / 3),
                                         shot(3, from: "Green", to: "Hole", leftYards: 0)])
        let report = StrokesGained.analyze([Array(repeating: clean, count: 8) + [wet]])
        XCTAssertEqual(report.holes, 9)
        XCTAssertEqual(report.penaltyStrokes, 1)
        XCTAssertEqual(report.penaltiesPer18, -2, accuracy: 0.001)
        assertAddsUp(report)
    }

    func testNothingToAnalyze() {
        for report in [StrokesGained.analyze([]), StrokesGained.analyze([[]])] {
            XCTAssertEqual(report.holes, 0)
            XCTAssertEqual(report.rounds, 0)
            XCTAssertEqual(report.penaltyStrokes, 0)
            XCTAssertNil(report.weakest)
            XCTAssertNil(report.scrambleShare)
            XCTAssertNil(report.threePuttShare)
            assertAddsUp(report)
            XCTAssertTrue(report.categories.allSatisfy { $0.per18 == 0 && !$0.per18.isNaN })
        }
    }

    /// Many random holes: whatever the lies and distances, every followed
    /// hole adds up, penalties are never positive, and a hole without a
    /// penalty lie or a missing stroke has no penalties at all.
    func testRandomHolesAlwaysAddUp() {
        var random = SeededRandom(seed: 42)
        let lies = ["Fairway", "Rough", "LIGHT_ROUGH", "Bunker", "Greenside bunker", "Trees", "Fringe", "Water", ""]
        var followed = 0
        for index in 0..<2000 {
            let par = [3, 4, 4, 5][index % 4]
            let length = Double(par == 3 ? 120 + random.next(80) : par == 4 ? 300 + random.next(150) : 470 + random.next(100))
            var left = length
            var shots: [Scorecard.HoleShot] = []
            var hasPenaltyLie = false
            var from = "Tee"
            while left > 0.5 && shots.count < 8 {
                left = left < 15 ? left * Double(random.next(60)) / 100 : left * Double(5 + random.next(50)) / 100
                let onGreen = left < 12
                let to = onGreen ? "Green" : lies[random.next(lies.count)]
                if to == "Water" { hasPenaltyLie = true }
                shots.append(shot(shots.count + 1, from: from, to: to, leftYards: left))
                from = onGreen ? "Green" : (random.next(4) == 0 ? lies[random.next(lies.count - 2)] : to)
                if left < 1 { left = 0 }
            }
            if left == 0, let last = shots.popLast() {
                shots.append(shot(last.shotNumber ?? 0, from: last.launchLie ?? "", to: "Hole", leftYards: 0))
            }
            let swings = shots.count + (hasPenaltyLie ? shots.filter { $0.finalLie == "Water" }.count : 0)
            let score = swings + random.next(3) // sometimes strokes TrackMan didn't list
            let hole = Scorecard.Hole(holeNumber: 1 + index % 18, par: par, distance: length * m, grossScore: score, shots: shots)
            let report = StrokesGained.analyze([[hole]])
            assertAddsUp(report)
            guard report.holes == 1 else { continue }
            followed += 1
            if !hasPenaltyLie && score == swings && left == 0 {
                XCTAssertEqual(report.penaltyStrokes, 0, "\(shots)")
            }
        }
        XCTAssertGreaterThan(followed, 500)
    }

    func testGreensideLies() {
        XCTAssertEqual(Lie(trackMan: "Greenside bunker"), .sand)
        XCTAssertEqual(Lie(trackMan: "GREENSIDE_BUNKER"), .sand)
        XCTAssertEqual(Lie(trackMan: "Greenside rough"), .rough)
        XCTAssertEqual(Lie(trackMan: "Greenside"), .fringe)
        XCTAssertEqual(Lie(trackMan: "Fairway bunker"), .sand)
        XCTAssertEqual(Lie(trackMan: "Putting green"), .green)
    }

    /// A bunker shot next to the green is short game, not a putt.
    func testGreensideBunkerIsShortGame() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 3, distance: 160 * m, grossScore: 4,
                                  shots: [shot(1, from: "Tee", to: "Greenside bunker", leftYards: 15),
                                          shot(2, from: "Greenside bunker", to: "Green", leftYards: 2),
                                          shot(3, from: "Green", to: "Green", leftYards: 1.0 / 3),
                                          shot(4, from: "Green", to: "Hole", leftYards: 0)])
        let report = StrokesGained.analyze([[hole]])
        let shots = Dictionary(uniqueKeysWithValues: report.categories.map { ($0.category, $0.shots) })
        XCTAssertEqual(shots[.shortGame], 1)
        XCTAssertEqual(shots[.putting], 2)
        assertAddsUp(report)
    }

    // MARK: Misread pin distances

    /// distanceFromPin given where each shot started, no travel distances,
    /// and a tee well off the scorecard length (a forward tee). Read as
    /// "where it finished", every shot lands one shot late: the first putt
    /// starts from where the approach was hit, 150 yards out, and putting
    /// gains strokes on a tour pro. That's how putting came out at +10 per 18.
    func testStartConventionWithoutTravelDoesNotInflatePutting() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 5, putts: 2,
                                  shots: [tracked(1, from: "Tee", to: "Fairway", pin: 320, total: nil),
                                          tracked(2, from: "Fairway", to: "Green", pin: 150, total: nil),
                                          tracked(3, from: "Green", to: "Green", pin: 30.0 / 3, total: nil),
                                          tracked(4, from: "Green", to: "Hole", pin: 2.0 / 3, total: nil)])
        let finishes = PinDistances.finishes(hole.shots!, holeMeters: 400 * m).map { $0.map { ($0 / m).rounded() } }
        XCTAssertEqual(finishes, [150, 10, 1, nil])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 1, "\(report.skipped)")
        XCTAssertEqual(report.putting.first?.label, "20–40 ft")
        let putting = report.categories.first { $0.category == .putting }!
        XCTAssertEqual(putting.shots, 2)
        XCTAssertEqual(putting.strokes, 1.98 - 2, accuracy: 0.001)
        assertAddsUp(report)
    }

    /// The same misreading with putts entered as a count: the approach can't
    /// be placed, so the hole is left out rather than scored from 150 yards.
    func testStartConventionWithEnteredPuttsIsLeftOut() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 5, putts: 2,
                                  shots: [tracked(1, from: "Tee", to: "Fairway", pin: 320, total: nil),
                                          tracked(2, from: "Fairway", to: "Green", pin: 150, total: nil),
                                          tracked(3, from: "Fairway", to: "Green", pin: 40, total: nil)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 0)
        XCTAssertTrue(report.categories.allSatisfy { $0.shots == 0 })
    }

    /// Whatever the reading, a putt from over 120 feet isn't believed.
    func testImpossiblePuttIsLeftOutAndSaysWhy() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 400 * m, grossScore: 3, putts: 1,
                                  shots: [tracked(1, from: "Tee", to: "Fairway", pin: 150, total: 250),
                                          tracked(2, from: "Fairway", to: "Green", pin: 90, total: 60),
                                          tracked(3, from: "Green", to: "Hole", pin: 0, total: 90)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 0)
        XCTAssertEqual(report.skipped.first?.reason, .puttTooLong)
    }

    /// A realistic round for a mid handicap: bogey golf with two putts from
    /// 30 feet everywhere. Total, putting and the per-18 figure all come out
    /// negative and believable.
    func testBogeyRoundReadsBelowTour() {
        let hole = Scorecard.Hole(holeNumber: 1, par: 4, distance: 380 * m, grossScore: 5, putts: 2,
                                  shots: [shot(1, from: "Tee", to: "Rough", leftYards: 160),
                                          shot(2, from: "Rough", to: "Rough", leftYards: 25),
                                          shot(3, from: "Rough", to: "Green", leftYards: 10),
                                          shot(4, from: "Green", to: "Green", leftYards: 1.0 / 3),
                                          shot(5, from: "Green", to: "Hole", leftYards: 0)])
        let report = StrokesGained.analyze([Array(repeating: hole, count: 18)])
        XCTAssertEqual(report.holes, 18)
        XCTAssertEqual(report.totalPer18, 18 * (StrokesBaseline.expected(.tee, yards: 380) - 5), accuracy: 0.001)
        XCTAssertLessThan(report.totalPer18, -15)
        let putting = report.categories.first { $0.category == .putting }!
        XCTAssertEqual(putting.per18, 18 * (1.98 - 2), accuracy: 0.001)
        assertAddsUp(report)
    }

    // MARK: GPS-tracked rounds (no distanceFromPin)

    /// A shot as TrackMan's GPS round tracking sends it: no distance to the
    /// pin, only the ground distance from start to finish (meters).
    private func gps(_ n: Int, _ club: String, _ from: String, _ to: String, _ meters: Double) -> Scorecard.HoleShot {
        Scorecard.HoleShot(shotNumber: n, club: club, launchLie: from, finalLie: to, total: meters, measurement: .init())
    }

    /// From a real round: only the holing putt is listed (7.8 m), while the
    /// scorecard counts two putts. That stroke used to be read as a penalty,
    /// and the putt as a one-putt from 24 yards worked out from the tee,
    /// +1.3 strokes on the hole. Now the hole is two putts from 7.8 m.
    func testHolingPuttOnlyCountsScorecardPutts() {
        let hole = Scorecard.Hole(holeNumber: 10, par: 4, distance: 347, grossScore: 5, putts: 2,
                                  shots: [gps(1, "Driver", "Tee", "Fairway", 188.6),
                                          gps(2, "4Hybrid", "Fairway", "Fairway", 133.8),
                                          gps(3, "56Wedge", "Fairway", "Green", 35.2),
                                          gps(4, "Putter", "Green", "HoleCup", 7.8)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 1, "\(report.skipped)")
        XCTAssertEqual(report.penaltyStrokes, 0)
        let putting = report.categories.first { $0.category == .putting }!
        let feet = 7.8 * Units.yardsPerMeter * 3
        XCTAssertEqual(putting.strokes, StrokesBaseline.expected(.green, yards: feet / 3) - 2, accuracy: 0.001)
        XCTAssertLessThan(putting.strokes, 0)
        XCTAssertEqual(report.putting.first?.label, "20–40 ft")
        assertAddsUp(report)
    }

    /// From a real round: the last listed putt stops on the green and the
    /// score leaves one stroke, a tap-in. Positions are worked back from it.
    func testLastPuttOnGreenIsATapIn() {
        let hole = Scorecard.Hole(holeNumber: 10, par: 5, distance: 432, grossScore: 6, putts: 2,
                                  shots: [gps(1, "Driver", "Tee", "Fairway", 168.8),
                                          gps(2, "5Wood", "Fairway", "Rough", 139.6),
                                          gps(3, "PitchingWedge", "Rough", "Fairway", 83.2),
                                          gps(4, "56Wedge", "Fairway", "Green", 6.7),
                                          gps(5, "Putter", "Green", "Green", 3.0)])
        let finishes = PinDistances.finishes(hole.shots!, holeMeters: 432, score: 6)
        XCTAssertEqual(finishes.map { $0.map { ($0 * 10).rounded() / 10 } }, [233.1, 93.5, 10.3, 3.6, 0.6])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 1, "\(report.skipped)")
        XCTAssertEqual(report.categories.first { $0.category == .putting }?.shots, 2)
        assertAddsUp(report)
    }

    /// A gap in TrackMan's shot numbers is a penalty stroke.
    func testSkippedShotNumberIsAPenalty() {
        let hole = Scorecard.Hole(holeNumber: 13, par: 4, distance: 338, grossScore: 7, putts: 2,
                                  shots: [gps(1, "Driver", "Tee", "Semirough", 146.8),
                                          gps(2, "5Wood", "Semirough", "Semirough", 125.7),
                                          gps(4, "5Wood", "Semirough", "Sand", 146.5),
                                          gps(5, "52Wedge", "Sand", "Green", 41.4),
                                          gps(6, "Putter", "Green", "Green", 4.1)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 1, "\(report.skipped)")
        XCTAssertEqual(report.penaltyStrokes, 1)
        assertAddsUp(report)
    }

    /// The approach finishes on the green, nothing after it is listed, and
    /// there's no distance to the pin: where the putts start is unknown, so
    /// the hole is left out rather than guessed.
    func testUnknownPuttStartIsLeftOut() {
        let hole = Scorecard.Hole(holeNumber: 14, par: 4, distance: 328, grossScore: 4, putts: 2,
                                  shots: [gps(1, "Driver", "Tee", "Fairway", 190),
                                          gps(2, "8Iron", "Fairway", "Green", 130)])
        let report = StrokesGained.analyze([[hole]])
        XCTAssertEqual(report.holes, 0)
        XCTAssertEqual(report.skipped.first?.reason, .missingDistance)
    }

    // MARK: Time frames

    func testRoundWindows() {
        let calendar = Calendar(identifier: .gregorian)
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        let days = [0, 3, 20, 40, 100, 200, 400]
        let dates = days.map { calendar.date(byAdding: .day, value: -$0, to: now)! }
        let shuffled = [dates[3], dates[0], dates[6], dates[1], dates[5], dates[2], dates[4]]
        func pick(_ window: RoundWindow) -> [Int] {
            window.select(shuffled, date: { $0 }, now: now, calendar: calendar)
                .map { calendar.dateComponents([.day], from: $0, to: now).day! }
        }
        XCTAssertEqual(pick(.last5), [0, 3, 20, 40, 100])
        XCTAssertEqual(pick(.month), [0, 3, 20])
        XCTAssertEqual(pick(.threeMonths), [0, 3, 20, 40])
        XCTAssertEqual(pick(.sixMonths), [0, 3, 20, 40, 100])
        XCTAssertEqual(pick(.year), [0, 3, 20, 40, 100, 200])
        XCTAssertEqual(pick(.all), days)
        XCTAssertEqual(RoundWindow.month.select([Date](), date: { $0 }, now: now), [])
    }

    /// The trends page's time frames map onto these by label.
    func testRoundWindowLabels() {
        XCTAssertEqual(["1M", "3M", "6M", "1Y", "All"].compactMap(RoundWindow.init(rawValue:)),
                       [.month, .threeMonths, .sixMonths, .year, .all])
    }

    // MARK: - Baselines and handicaps

    private var bogeyHole: Scorecard.Hole {
        Scorecard.Hole(holeNumber: 1, par: 4, distance: 380 * m, grossScore: 5, putts: 2,
                       shots: [shot(1, from: "Tee", to: "Rough", leftYards: 160),
                               shot(2, from: "Rough", to: "Rough", leftYards: 25),
                               shot(3, from: "Rough", to: "Green", leftYards: 10),
                               shot(4, from: "Green", to: "Green", leftYards: 1.0 / 3),
                               shot(5, from: "Green", to: "Hole", leftYards: 0)])
    }

    func testBaselinesGetEasierWithHandicap() {
        for lie in Lie.allCases {
            for yards in [3.0, 30, 150, 400] {
                let tour = StrokesBaseline.expected(lie, yards: yards)
                XCTAssertEqual(StrokesBaseline.expected(lie, yards: yards, handicap: StrokesBaseline.tourHandicap), tour)
                var last = tour
                for level in StrokesBaselineLevel.allCases.dropFirst() {
                    let value = StrokesBaseline.expected(lie, yards: yards, handicap: level.handicap)
                    XCTAssertGreaterThan(value, last, "\(lie) \(yards) \(level)")
                    last = value
                }
            }
        }
        // A tap-in is a tap-in for everyone.
        XCTAssertEqual(StrokesBaseline.expected(.green, yards: 1.0 / 3, handicap: 20), 1.0, accuracy: 0.001)
    }

    /// Over a typical 6,800 yard par 72, each handicap point is worth about
    /// a stroke, from a plus 3 tour pro.
    func testTypicalCourseCostsAboutAStrokePerHandicapPoint() {
        func course(_ handicap: Double) -> Double {
            10 * StrokesBaseline.expected(.tee, yards: 400, handicap: handicap)
                + 4 * StrokesBaseline.expected(.tee, yards: 520, handicap: handicap)
                + 4 * StrokesBaseline.expected(.fairway, yards: 180, handicap: handicap)
        }
        let tour = course(StrokesBaseline.tourHandicap)
        for handicap in [0.0, 10, 18, 25] {
            XCTAssertEqual(course(handicap) - tour, handicap - StrokesBaseline.tourHandicap, accuracy: 1.5, "\(handicap)")
        }
    }

    /// Amateurs lose the most strokes on approach shots, then off the tee
    /// (Arccos: approach about 38% of the gap, driving 26%). On a typical
    /// bogey golfer's par 4, a drive into the rough, an approach that misses
    /// the green and a chip to 14 feet, the reference handicap's added
    /// strokes should fall the same way.
    func testAmateursLoseMostOnApproach() {
        let tee = StrokesBaseline.extra(.tee, yards: 400)
        let afterDrive = StrokesBaseline.extra(.rough, yards: 180)
        let afterApproach = StrokesBaseline.extra(.rough, yards: 20)
        let afterChip = StrokesBaseline.extra(.green, yards: 14.0 / 3)
        let driving = tee - afterDrive
        let approach = afterDrive - afterApproach
        let shortGame = afterApproach - afterChip
        XCTAssertGreaterThan(approach, driving)
        XCTAssertGreaterThan(driving, shortGame)
        XCTAssertGreaterThan(afterChip, 0)
        // A par 3 tee shot is an approach too, and costs about as much as one.
        XCTAssertEqual(StrokesBaseline.extra(.tee, yards: 175), StrokesBaseline.extra(.fairway, yards: 175), accuracy: 0.1)
    }

    func testEasierBaselineGainsMoreAndStillAddsUp() {
        let rounds = [Array(repeating: bogeyHole, count: 18)]
        let tour = StrokesGained.analyze(rounds)
        let scratch = StrokesGained.analyze(rounds, against: .scratch)
        let fifteen = StrokesGained.analyze(rounds, against: .fifteen)
        XCTAssertEqual(tour.baseline, .tour)
        XCTAssertEqual(scratch.baseline, .scratch)
        XCTAssertGreaterThan(scratch.totalPer18, tour.totalPer18)
        XCTAssertGreaterThan(fifteen.totalPer18, scratch.totalPer18)
        // Bogey golf loses strokes to a scratch golfer, about breaks even with a 15.
        XCTAssertLessThan(scratch.totalPer18, -10)
        XCTAssertEqual(fifteen.totalPer18, 0, accuracy: 3)
        for report in [tour, scratch, fifteen] { assertAddsUp(report) }
        // Handicaps don't depend on the baseline.
        XCTAssertEqual(tour.handicaps, scratch.handicaps)
    }

    /// The handicap for a part of the game is the baseline that makes its
    /// strokes gained zero.
    func testHandicapZeroesStrokesGained() {
        let rounds = [Array(repeating: bogeyHole, count: 18)]
        let handicaps = StrokesGained.analyze(rounds).handicaps
        let total = try! XCTUnwrap(handicaps.total)
        // Bogey golf on every hole is a mid-teens handicap.
        XCTAssertEqual(total, 16, accuracy: 3)
        XCTAssertEqual(StrokesGained.report(rounds, handicap: total).totalPer18, 0, accuracy: 0.001)
        XCTAssertFalse(handicaps.categories.isEmpty)
        for category in handicaps.categories where category.handicap > -10 && category.handicap < 54 {
            let report = StrokesGained.report(rounds, handicap: category.handicap)
            let gain = report.categories.first { $0.category == category.category }!
            XCTAssertEqual(gain.strokes, 0, accuracy: 0.001, "\(category.category)")
        }
        XCTAssertEqual(handicaps.weakest?.handicap, handicaps.categories.map(\.handicap).max())
        // No penalty strokes means no penalties handicap, not a plus 7.
        XCTAssertNil(handicaps.penalties)
        XCTAssertFalse(handicaps.courseAdjusted)
    }

    /// A golfer who scores what their index typically scores on a course
    /// (par plus course handicap plus 3) plays to that index, whatever the
    /// yardage tables say, and every part of the game moves by the same
    /// amount.
    func testCourseHandicapCorrectsForDifficulty() {
        let rounds = [Array(repeating: bogeyHole, count: 18)]
        let plain = StrokesGained.analyze(rounds).handicaps
        // Bogey golf, 90 on a par 72: typical for a 12 index whose course
        // handicap there is 15.
        let hard = StrokesGained.analyze(rounds, courses: [CourseDifficulty(courseHandicap: 15, index: 12)]).handicaps
        XCTAssertTrue(hard.courseAdjusted)
        XCTAssertEqual(try! XCTUnwrap(hard.total), 12, accuracy: 0.001)
        let shift = try! XCTUnwrap(hard.total) - XCTUnwrap(plain.total)
        XCTAssertEqual(hard.categories.count, plain.categories.count)
        for (adjusted, raw) in zip(hard.categories, plain.categories) where raw.handicap > -10 && raw.handicap < 54 {
            XCTAssertEqual(adjusted.handicap - raw.handicap, shift, accuracy: 0.001, "\(raw.category)")
        }
        // The same score on a course that plays harder reads as a lower handicap.
        let harder = StrokesGained.analyze(rounds, courses: [CourseDifficulty(courseHandicap: 20, index: 12)]).handicaps
        XCTAssertLessThan(try! XCTUnwrap(harder.total), 12)
        // Strokes gained itself isn't touched.
        XCTAssertEqual(StrokesGained.analyze(rounds, courses: [CourseDifficulty(courseHandicap: 15, index: 12)]).totalPer18,
                       StrokesGained.analyze(rounds).totalPer18)
        // A round without a course handicap is read by length alone.
        XCTAssertEqual(StrokesGained.analyze(rounds, courses: [nil]).handicaps, plain)
    }

    /// Nine holes count half a course handicap.
    func testCourseHandicapOverNineHoles() {
        let rounds = [Array(repeating: bogeyHole, count: 9)]
        // 45 on a par 36: par + (course handicap 15 + 3) / 2.
        let handicaps = StrokesGained.analyze(rounds, courses: [CourseDifficulty(courseHandicap: 15, index: 12)]).handicaps
        XCTAssertEqual(try! XCTUnwrap(handicaps.total), 12, accuracy: 0.001)
    }

    func testPenaltyHandicapRoundTrips() {
        for handicap in [-3.0, 0, 12, 30] {
            let per18 = StrokesBaseline.penaltiesPer18(handicap: handicap)
            XCTAssertEqual(StrokesBaseline.handicap(penaltiesPer18: per18), handicap, accuracy: 1e-9)
        }
    }

    func testNoHandicapsWithoutRounds() {
        let handicaps = StrokesGained.analyze([]).handicaps
        XCTAssertTrue(handicaps.categories.isEmpty)
        XCTAssertNil(handicaps.total)
        XCTAssertNil(handicaps.penalties)
    }
}

/// A small repeatable generator so random tests fail the same way twice.
struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next(_ bound: Int) -> Int {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Int((state >> 33) % UInt64(bound))
    }
}
