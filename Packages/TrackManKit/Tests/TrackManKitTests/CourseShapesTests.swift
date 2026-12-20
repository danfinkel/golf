import XCTest
@testable import TrackManKit

final class CourseShapesTests: XCTestCase {
    private let m = 1 / Units.yardsPerMeter // meters per yard

    private func square(_ kind: CourseShapes.Kind, east: Double, north: Double, half: Double = 5) -> CourseShapes.Feature {
        CourseShapes.Feature(kind: kind, ring: [[east - half, north - half], [east + half, north - half],
                                                [east + half, north + half], [east - half, north + half]])
    }

    private func center(_ shape: HoleOverlayShape) -> HolePoint {
        let n = Double(shape.points.count)
        return HolePoint(x: shape.points.map(\.x).reduce(0, +) / n, y: shape.points.map(\.y).reduce(0, +) / n)
    }

    /// A straight 400 yard hole running north: the green lands on the pin
    /// and a bunker 20 m east of the line lands about 22 yards right.
    func testStraightHoleLinesUpWithPin() throws {
        let length = 400 * m
        let shapes = CourseShapes(
            holes: [.init(ref: "1", par: 4, line: [[0, 0], [0, length]])],
            features: [square(.green, east: 0, north: length, half: 12),
                       square(.bunker, east: 20, north: 200),
                       square(.fairway, east: -500, north: 200)], // another hole, far away
            source: nil)
        let overlay = try XCTUnwrap(HoleOverlayBuilder.overlay(holeNumber: 1, par: 4, lengthYards: 400, shapes: shapes))

        let green = try XCTUnwrap(overlay.shapes(of: .green).first)
        XCTAssertEqual(center(green).x, 0, accuracy: 0.5)
        XCTAssertEqual(center(green).y, 400, accuracy: 0.5)
        let bunker = try XCTUnwrap(overlay.shapes(of: .bunker).first)
        XCTAssertEqual(center(bunker).x, 20 * Units.yardsPerMeter, accuracy: 0.5)
        XCTAssertEqual(center(bunker).y, 200 * Units.yardsPerMeter, accuracy: 0.5)
        XCTAssertTrue(overlay.shapes(of: .fairway).isEmpty, "shapes far from the hole aren't drawn")
    }

    /// A dogleg right: shapes on the second leg are laid along the straight
    /// line, so a green at the end of the bent line still lands on the pin.
    func testDoglegIsStraightened() throws {
        // 250 m north, then 100 m east: 350 m in all.
        let shapes = CourseShapes(
            holes: [.init(ref: "5", par: 4, line: [[0, 0], [0, 250], [100, 250]])],
            features: [square(.green, east: 100, north: 250, half: 12),
                       square(.bunker, east: 60, north: 235)], // right of the second leg
            source: nil)
        let yards = 350 * Units.yardsPerMeter
        let overlay = try XCTUnwrap(HoleOverlayBuilder.overlay(holeNumber: 5, par: 4, lengthYards: yards, shapes: shapes))

        let green = center(try XCTUnwrap(overlay.shapes(of: .green).first))
        XCTAssertEqual(green.y, yards, accuracy: 1)
        XCTAssertEqual(green.x, 0, accuracy: 1)
        let bunker = center(try XCTUnwrap(overlay.shapes(of: .bunker).first))
        XCTAssertEqual(bunker.x, 15 * Units.yardsPerMeter, accuracy: 1, "15 m right of the second leg")
        XCTAssertEqual(bunker.y, 310 * Units.yardsPerMeter, accuracy: 1)
    }

    /// The green lines up with the pin when the mapped tee is further back
    /// than the one played.
    func testDifferentTeeShiftsToThePin() throws {
        let shapes = CourseShapes(holes: [.init(ref: "2", par: 4, line: [[0, 0], [0, 400 * m]])],
                                  features: [square(.green, east: 0, north: 400 * m, half: 12)], source: nil)
        let overlay = try XCTUnwrap(HoleOverlayBuilder.overlay(holeNumber: 2, par: 4, lengthYards: 370, shapes: shapes))
        XCTAssertEqual(center(try XCTUnwrap(overlay.shapes(of: .green).first)).y, 370, accuracy: 0.5)
    }

    /// Holes are often mapped from the back tees: a 336 yard hole from the
    /// forward tees still matches a 438 yard mapped line.
    func testBackTeeMappingStillMatches() {
        XCTAssertTrue(HoleOverlayBuilder.lengthsAgree(mapped: 438, played: 336))
        XCTAssertTrue(HoleOverlayBuilder.lengthsAgree(mapped: 600, played: 440))
        XCTAssertTrue(HoleOverlayBuilder.lengthsAgree(mapped: 155, played: 128))
        XCTAssertFalse(HoleOverlayBuilder.lengthsAgree(mapped: 300, played: 400))
        XCTAssertFalse(HoleOverlayBuilder.lengthsAgree(mapped: 560, played: 380))
    }

    func testMismatchedHolesDrawNothing() {
        let shapes = CourseShapes(holes: [.init(ref: "3", par: 4, line: [[0, 0], [0, 400 * m]])],
                                  features: [square(.green, east: 0, north: 400 * m)], source: nil)
        XCTAssertNotNil(HoleOverlayBuilder.overlay(holeNumber: 3, par: 4, lengthYards: 400, shapes: shapes))
        XCTAssertNil(HoleOverlayBuilder.overlay(holeNumber: 4, par: 4, lengthYards: 400, shapes: shapes), "other hole number")
        XCTAssertNil(HoleOverlayBuilder.overlay(holeNumber: 3, par: 5, lengthYards: 400, shapes: shapes), "other par")
        XCTAssertNil(HoleOverlayBuilder.overlay(holeNumber: 3, par: 4, lengthYards: 520, shapes: shapes), "played much longer than mapped")
        XCTAssertNil(HoleOverlayBuilder.overlay(holeNumber: 3, par: 4, lengthYards: 260, shapes: shapes), "mapped much longer than played")
        XCTAssertNil(HoleOverlayBuilder.overlay(holeNumber: nil, par: 4, lengthYards: 400, shapes: shapes))
    }

    /// Several courses mapped together (Bethpage has five, each with a hole
    /// 1): the one whose length is closest is used.
    func testPicksTheHoleWhoseLengthMatches() throws {
        let shapes = CourseShapes(
            holes: [.init(ref: "1", par: 4, line: [[0, 0], [0, 330 * m]]),
                    .init(ref: "Hole 1", par: 4, line: [[1000, 0], [1000, 430 * m]])],
            features: [square(.green, east: 0, north: 330 * m, half: 12),
                       square(.green, east: 1000, north: 430 * m, half: 12)],
            source: nil)
        let overlay = try XCTUnwrap(HoleOverlayBuilder.overlay(holeNumber: 1, par: 4, lengthYards: 425, shapes: shapes))
        let greens = overlay.shapes(of: .green)
        XCTAssertEqual(greens.count, 1)
        XCTAssertEqual(center(greens[0]).x, 0, accuracy: 1, "the green of the 430 yard hole")
    }

    func testHoleMappedGreenToTeeIsTurnedAround() throws {
        let shapes = CourseShapes(holes: [.init(ref: "7", par: 3, line: [[0, 150 * m], [0, 0]])],
                                  features: [square(.green, east: 0, north: 150 * m, half: 10)], source: nil)
        let overlay = try XCTUnwrap(HoleOverlayBuilder.overlay(holeNumber: 7, par: 3, lengthYards: 150, shapes: shapes))
        XCTAssertEqual(center(try XCTUnwrap(overlay.shapes(of: .green).first)).y, 150, accuracy: 0.5)
    }

    func testDecodesServerJSONAndSkipsUnknownKinds() throws {
        let json = """
        {"holes":[{"ref":"1","par":3,"line":[[0,0],[0,140]]}],
         "features":[{"kind":"green","ring":[[-8,132],[8,132],[8,148],[-8,148]]},
                     {"kind":"clubhouse","ring":[[-8,100],[8,100],[8,110]]}],
         "source":"https://www.openstreetmap.org/way/1"}
        """
        let shapes = try JSONDecoder().decode(CourseShapes.self, from: Data(json.utf8))
        XCTAssertEqual(shapes.holes.first?.number, 1)
        let overlay = try XCTUnwrap(HoleOverlayBuilder.overlay(holeNumber: 1, par: 3, lengthYards: 140 * Units.yardsPerMeter, shapes: shapes))
        XCTAssertEqual(overlay.shapes.map(\.kind), [.green])
    }

    func testEveryDemoHoleHasShapes() throws {
        let demo = DemoData(now: Date(timeIntervalSince1970: 1_790_000_000))
        let round = try XCTUnwrap(demo.scorecards.first)
        for hole in round.holes ?? [] {
            let yards = Units.yards(fromMeters: try XCTUnwrap(hole.distance))
            let overlay = try XCTUnwrap(HoleOverlayBuilder.overlay(holeNumber: hole.holeNumber, par: hole.par,
                                                                    lengthYards: yards, shapes: DemoCourseShapes.shapes),
                                        "hole \(hole.holeNumber ?? 0)")
            let green = center(try XCTUnwrap(overlay.shapes(of: .green).first))
            XCTAssertEqual(green.x, 0, accuracy: 2, "hole \(hole.holeNumber ?? 0)")
            XCTAssertEqual(green.y, yards + 2 * Units.yardsPerMeter, accuracy: 3, "hole \(hole.holeNumber ?? 0)")
            XCTAssertFalse(overlay.shapes(of: .fairway).isEmpty)
        }
    }
}
