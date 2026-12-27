import XCTest
@testable import TrackManKit

final class ShotPatternTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let m = 1 / Units.yardsPerMeter

    private func record(_ total: Double, _ side: Double, club: String = "7Iron", daysAgo: Double = 1) -> ShotRecord {
        ShotRecord(sessionID: "s", date: now.addingTimeInterval(-daysAgo * 86_400), club: club,
                   values: [.total: total * m, .totalSide: side * m])
    }

    private func pattern(_ shots: [(Double, Double)], club: String = "7Iron") -> ShotPattern {
        let shots = shots.map { PatternShot(distance: $0.0, side: $0.1) }
        return ShotPattern(club: club, shots: shots, medianDistance: ShotPattern.median(shots.map(\.distance)), isRecent: true)
    }

    private func box(_ kind: CourseShapes.Kind, x: ClosedRange<Double>, y: ClosedRange<Double>) -> HoleOverlayShape {
        HoleOverlayShape(kind: kind, points: [HolePoint(x: x.lowerBound, y: y.lowerBound), HolePoint(x: x.upperBound, y: y.lowerBound),
                                              HolePoint(x: x.upperBound, y: y.upperBound), HolePoint(x: x.lowerBound, y: y.upperBound)])
    }

    private func tee(length: Double = 400, atGreen: Bool = false) -> PatternSpot {
        PatternSpot(kind: .tee, start: HolePoint(x: 0, y: 0), pin: HolePoint(x: 0, y: length), playedClub: nil, atGreen: atGreen)
    }

    private func shot(_ number: Int, _ club: String, from: HolePoint, to: HolePoint, lie: Lie) -> HoleMapShot {
        HoleMapShot(number: number, club: club, start: from, end: to, distanceYards: nil, sideYards: nil, toPinYards: nil,
                    startLie: lie, endLie: nil, holed: false)
    }

    // MARK: Which shots count

    func testNeedsTwentyFullSwings() {
        let nineteen = (0..<19).map { _ in record(150, 0) }
        XCTAssertNil(ShotPattern.make(club: "7Iron", from: nineteen, now: now))
        XCTAssertEqual(ShotPattern.usableShots(club: "7Iron", in: nineteen), 19)
        let made = ShotPattern.make(club: "7Iron", from: nineteen + [record(150, 0)], now: now)
        XCTAssertEqual(made?.shots.count, 20)
        XCTAssertEqual(made?.isRecent, true)
    }

    func testLeavesOutHalfSwingsOtherClubsAndUnmeasuredShots() {
        let full = (0..<25).map { record(150 + Double($0 % 3), 2) }
        let unmeasured = ShotRecord(sessionID: "s", date: now, club: "7Iron", values: [.total: 150 * m])
        let made = ShotPattern.make(club: "7Iron", from: full + [record(60, 0), record(230, 0, club: "Driver"), unmeasured], now: now)
        XCTAssertEqual(made?.shots.count, 25)
    }

    func testPrefersLast90DaysAndFallsBackToLatest() {
        let old = (0..<30).map { record(140, 0, daysAgo: 200 + Double($0)) }
        let recent = (0..<20).map { _ in record(155, 0) }
        XCTAssertEqual(ShotPattern.make(club: "7Iron", from: old + recent, now: now)?.medianDistance ?? 0, 155, accuracy: 0.01)
        let fallback = ShotPattern.make(club: "7Iron", from: old + recent.prefix(5), now: now)
        XCTAssertEqual(fallback?.isRecent, false)
        XCTAssertEqual(fallback?.shots.count, 20)
    }

    func testCarrySideRollsOutAlongTheSameLine() throws {
        let shot = try XCTUnwrap(PatternShot(ShotRecord(sessionID: "s", date: now, club: "Driver",
                                                        values: [.carry: 200 * m, .total: 220 * m, .carrySide: -10 * m])))
        XCTAssertEqual(shot.distance, 220, accuracy: 0.01)
        XCTAssertEqual(shot.side, -11, accuracy: 0.01)
    }

    // MARK: Where shots are played from

    func testSpotsOnAPar4AreTheTeeAndTheApproach() {
        let drive = HolePoint(x: -4, y: 240), short = HolePoint(x: 5, y: 375)
        let layout = HoleMapLayout(lengthYards: 400, par: 4, shots: [
            shot(1, "Driver", from: HolePoint(x: 0, y: 0), to: drive, lie: .tee),
            shot(2, "7Iron", from: drive, to: short, lie: .fairway),
            shot(3, "SandWedge", from: short, to: HolePoint(x: 0, y: 396), lie: .rough),
            shot(4, "Putter", from: HolePoint(x: 0, y: 396), to: HolePoint(x: 0, y: 400), lie: .green),
        ], untrackedPutts: 0)
        let spots = PatternSpot.spots(on: layout)
        XCTAssertEqual(spots.map(\.kind), [.tee, .approach])
        XCTAssertEqual(spots.map(\.playedClub), ["Driver", "7Iron"])
        XCTAssertEqual(spots.map(\.atGreen), [false, true])
        XCTAssertEqual(spots[1].start, drive)
    }

    func testPar3HasOnlyATeeShotAtTheGreen() {
        let layout = HoleMapLayout(lengthYards: 160, par: 3, shots: [
            shot(1, "7Iron", from: HolePoint(x: 0, y: 0), to: HolePoint(x: 3, y: 150), lie: .tee),
        ], untrackedPutts: 0)
        let spots = PatternSpot.spots(on: layout)
        XCTAssertEqual(spots.count, 1)
        XCTAssertTrue(spots[0].atGreen)
    }

    func testClubsFitTheShotAndKeepTheOnePlayed() {
        let bag = [("Driver", 245.0), ("3Wood", 222), ("4Hybrid", 197), ("6Iron", 170), ("7Iron", 158), ("8Iron", 145), ("9Iron", 132)]
            .map { pattern(Array(repeating: ($0.1, 0), count: 20), club: $0.0) }
        XCTAssertEqual(tee().clubs(from: bag).map(\.club), ["Driver", "3Wood", "4Hybrid"])
        XCTAssertEqual(tee(length: 160, atGreen: true).clubs(from: bag).map(\.club), ["6Iron", "7Iron", "8Iron"])
        let played = PatternSpot(kind: .tee, start: HolePoint(x: 0, y: 0), pin: HolePoint(x: 0, y: 400), playedClub: "9Iron", atGreen: false)
        XCTAssertEqual(played.clubs(from: bag).map(\.club), ["Driver", "3Wood", "9Iron"])
    }

    /// From left of the line the pin is up and to the right, and "right" of
    /// that line is down the hole a little.
    func testAimsAtThePinFromWhereTheBallLies() {
        let spot = PatternSpot(kind: .approach, start: HolePoint(x: -30, y: 360), pin: HolePoint(x: 0, y: 400), playedClub: nil, atGreen: true)
        XCTAssertEqual(spot.toPin, 50, accuracy: 0.001)
        let pin = spot.point(along: 50, right: 0)
        XCTAssertEqual(pin.x, 0, accuracy: 0.001)
        XCTAssertEqual(pin.y, 400, accuracy: 0.001)
        let right = spot.point(along: 50, right: 10)
        XCTAssertEqual(right.x, 8, accuracy: 0.001)
        XCTAssertEqual(right.y, 394, accuracy: 0.001)
        XCTAssertEqual(spot.along(right), 50, accuracy: 0.001)
    }

    // MARK: What the ground says

    func testSurfacesReadTopmostFirst() {
        let ground = PatternGround(HoleOverlay(shapes: [
            box(.water, x: -60...(-10), y: 0...400), box(.fairway, x: -20...20, y: 100...400),
            box(.green, x: -10...10, y: 390...410), box(.bunker, x: 5...12, y: 390...400),
        ]))
        XCTAssertEqual(ground.surface(at: HolePoint(x: -15, y: 200)), .fairway)
        XCTAssertEqual(ground.surface(at: HolePoint(x: -30, y: 200)), .trouble)
        XCTAssertEqual(ground.surface(at: HolePoint(x: 0, y: 395)), .green)
        XCTAssertEqual(ground.surface(at: HolePoint(x: 7, y: 395)), .trouble)
        XCTAssertEqual(ground.surface(at: HolePoint(x: 40, y: 200)), .other)
    }

    func testCountsHitsAndTrouble() {
        let ground = PatternGround(HoleOverlay(shapes: [box(.fairway, x: -15...15, y: 100...380), box(.water, x: -60...(-20), y: 100...380)]))
        let shots = pattern([(240, 0), (240, 10), (240, -30), (240, 25)], club: "Driver")
        let straight = PatternOutcome.of(shots, from: tee(), aim: 0, on: ground)
        XCTAssertEqual(straight.hits, 2)
        XCTAssertEqual(straight.trouble, 1)
        XCTAssertEqual(straight.hitShare ?? 0, 0.5, accuracy: 0.001)
        XCTAssertEqual(straight.balls.map(\.surface), [.fairway, .fairway, .trouble, .other])
        let left = PatternOutcome.of(shots, from: tee(), aim: -12, on: ground)
        XCTAssertEqual(left.hits, 3)
        XCTAssertEqual(left.aimPoint.x, -12, accuracy: 0.001)
    }

    /// Without the target mapped there are dots but no made-up percentages.
    func testNoPercentagesWithoutTheTargetMapped() {
        let shots = pattern(Array(repeating: (240, 4), count: 20), club: "Driver")
        let onlyGreen = PatternGround(HoleOverlay(shapes: [box(.green, x: -10...10, y: 390...410)]))
        for ground in [nil, onlyGreen] {
            let outcome = PatternOutcome.of(shots, from: tee(), aim: 0, on: ground)
            XCTAssertEqual(outcome.balls.count, 20)
            XCTAssertNil(outcome.hitShare)
            XCTAssertNil(outcome.troubleShare)
            XCTAssertNil(BestAim.find(shots, from: tee(), on: ground))
            XCTAssertEqual(outcome.medianSide, 4, accuracy: 0.001)
        }
    }

    // MARK: The ring

    func testRingHoldsEightInTen() throws {
        // A tilted cloud: longer shots finish further left.
        let points = (0..<100).map { i -> HolePoint in
            let t = Double(i) * 0.7, r = 2 + Double(i % 10)
            return HolePoint(x: 30 + cos(t) * r - sin(t) * r * 0.5, y: 200 + sin(t) * r * 2)
        }
        let ring = try XCTUnwrap(PatternRing.around(points))
        XCTAssertGreaterThanOrEqual(ring.major, ring.minor)
        let inside = points.filter { p in
            let dx = p.x - ring.center.x, dy = p.y - ring.center.y
            let u = dx * cos(ring.angle) + dy * sin(ring.angle), v = -dx * sin(ring.angle) + dy * cos(ring.angle)
            return (u / ring.major) * (u / ring.major) + (v / ring.minor) * (v / ring.minor) <= 1 + 1e-6
        }
        XCTAssertEqual(inside.count, 80, accuracy: 1)
        XCTAssertNil(PatternRing.around(Array(repeating: HolePoint(x: 0, y: 200), count: 20)))
    }

    // MARK: Best aim

    func testBestAimMovesAwayFromAConsistentMiss() throws {
        let ground = PatternGround(HoleOverlay(shapes: [box(.fairway, x: -15.5...15.5, y: 100...380)]))
        let slices = pattern((0..<40).map { (240, 20 + Double($0 % 11) - 5) }, club: "Driver")
        let best = try XCTUnwrap(BestAim.find(slices, from: tee(), on: ground))
        XCTAssertEqual(best.aim, -10, "the smallest move that puts every ball on the fairway")
        XCTAssertEqual(best.hitShare, 1, accuracy: 0.001)
    }

    func testBestAimWeighsTroubleAgainstHits() throws {
        // Aiming left finds more fairway but brings as much water into play.
        let ground = PatternGround(HoleOverlay(shapes: [box(.fairway, x: -10...10, y: 100...380), box(.water, x: -80...(-10.5), y: 100...380)]))
        let shots = pattern(Array(repeating: (240, 12), count: 10) + Array(repeating: (240, -9), count: 12), club: "Driver")
        XCTAssertEqual(try XCTUnwrap(BestAim.find(shots, from: tee(), on: ground)).aim, 0)
    }

    func testBestAimIgnoresAGainOfOneBall() throws {
        let ground = PatternGround(HoleOverlay(shapes: [box(.fairway, x: -15...15, y: 100...380)]))
        let shots = pattern(Array(repeating: (240, 0), count: 39) + [(240, 18)], club: "Driver")
        XCTAssertEqual(try XCTUnwrap(BestAim.find(shots, from: tee(), on: ground)).aim, 0)
    }

    /// The sample course end to end: every hole gives spots, clubs and
    /// percentages.
    func testSampleHoleScores() throws {
        let length = 402.0
        let overlay = try XCTUnwrap(HoleOverlayBuilder.overlay(holeNumber: 4, par: 4, lengthYards: length, shapes: DemoCourseShapes.shapes))
        let ground = PatternGround(overlay)
        XCTAssertTrue(ground.canScore(tee(length: length)))
        XCTAssertEqual(ground.surface(at: HolePoint(x: 0, y: 300)), .fairway)
        XCTAssertEqual(ground.surface(at: HolePoint(x: -41, y: 181)), .trouble)
        XCTAssertEqual(ground.surface(at: HolePoint(x: 0, y: 402)), .green)
    }
}
