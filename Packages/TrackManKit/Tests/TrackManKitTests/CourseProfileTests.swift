import XCTest
@testable import TrackManKit

final class CourseProfileTests: XCTestCase {
    private let m = 1 / Units.yardsPerMeter // meters per yard

    /// The sample course: par 72, 6,999 yards from the white tees.
    private var sampleHoles: [Scorecard.Hole] {
        let layout: [(par: Int, yards: Double, index: Int)] = [
            (4, 385, 7), (5, 512, 11), (3, 168, 15), (4, 402, 1), (4, 356, 13),
            (3, 192, 9), (5, 538, 3), (4, 371, 17), (4, 420, 5),
            (4, 395, 8), (3, 155, 18), (5, 505, 12), (4, 410, 2), (4, 342, 16),
            (4, 388, 6), (3, 205, 10), (5, 525, 14), (4, 430, 4),
        ]
        return layout.enumerated().map { offset, hole in
            Scorecard.Hole(holeNumber: offset + 1, par: hole.par, strokeIndex: hole.index,
                           distance: hole.yards * m, grossScore: hole.par + 1)
        }
    }

    func testSummaryUsesOnlyTheScorecard() throws {
        let profile = try XCTUnwrap(CourseProfile(courseName: " Sample  Pines Golf Club ", teeName: "White", holes: sampleHoles))

        XCTAssertEqual(profile.name, "Sample Pines Golf Club")
        XCTAssertEqual(profile.key, "sample pines golf club")
        XCTAssertEqual(profile.par, 72)
        XCTAssertEqual(profile.yards, 6699)
        XCTAssertEqual(profile.summary,
                       "A par-72 layout playing 6,699 yards from the White tees, with 4 par 3s, 10 par 4s and 4 par 5s. "
                       + "The longest is the 7th, a 538-yard par 5, and the hardest by stroke index is the 4th, 402 yards.")
        XCTAssertTrue(profile.facts.contains("Longest par 3: the 16th, par 3, 205 yards"), "\(profile.facts)")
        XCTAssertTrue(profile.facts.contains("Front nine par 36, 3,344 yards; back nine par 36, 3,355 yards"), "\(profile.facts)")
        XCTAssertTrue(profile.usesOnlyKnownNumbers(profile.summary))
        XCTAssertFalse(profile.usesOnlyKnownNumbers("A 7,100-yard par 71 test."))
        XCTAssertTrue(profile.scorecardText.contains("18: par 4, 430 yds"))
    }

    func testNineHolesWithoutLengths() throws {
        let holes = sampleHoles.prefix(9).map {
            Scorecard.Hole(holeNumber: $0.holeNumber, par: $0.par, grossScore: $0.grossScore)
        }
        let profile = try XCTUnwrap(CourseProfile(courseName: "Muni", teeName: nil, holes: holes))

        XCTAssertNil(profile.yards)
        XCTAssertEqual(profile.summary, "A 9-hole par-36 layout, with 2 par 3s, 5 par 4s and 2 par 5s.")
    }

    func testNoCourseNameOrParsMeansNoProfile() {
        XCTAssertNil(CourseProfile(courseName: "  ", teeName: "White", holes: sampleHoles))
        XCTAssertNil(CourseProfile(courseName: "Muni", teeName: nil,
                                   holes: [Scorecard.Hole(holeNumber: 1, par: nil, grossScore: 5)]))
    }

    func testOrdinals() {
        XCTAssertEqual([1, 2, 3, 4, 11, 12, 13, 21, 22].map(CourseProfile.ordinal),
                       ["1st", "2nd", "3rd", "4th", "11th", "12th", "13th", "21st", "22nd"])
    }
}
