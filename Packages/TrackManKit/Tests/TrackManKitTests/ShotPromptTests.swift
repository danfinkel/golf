import XCTest
@testable import TrackManKit

final class ShotPromptTests: XCTestCase {
    private let m = 1 / Units.yardsPerMeter

    private func shot(_ values: [ShotMetric: Double]) -> ShotRecord {
        ShotRecord(sessionID: "secret-id", date: utc("2026-11-20T15:00:00Z"), club: "7Iron", values: values)
    }

    func testPracticeShotIsComparedWithTheUsual() {
        let others = [shot([.carry: 150 * m, .carrySide: -4 * m, .clubPath: 1]),
                      shot([.carry: 160 * m, .carrySide: -8 * m, .clubPath: 3])]
        let draft = ShotPrompt.practice(id: "x", shot: shot([.carry: 140 * m, .carrySide: 12 * m, .clubPath: -2.5,
                                                             .impactOffset: 0.006]), others: others)
        let data = draft.data
        XCTAssertTrue(data.contains("7 Iron, a practice shot."), data)
        XCTAssertTrue(data.contains("average of my 2 other practice shots"), data)
        XCTAssertTrue(data.contains("- Carry: 140 yd (usual 155 yd ± 5 yd)"), data)
        XCTAssertTrue(data.contains("- Carry side: 12.0 yd right (usual 6.0 yd left ± 2.0 yd)"), data)
        XCTAssertTrue(data.contains("- Club path: 2.5° out-to-in (usual 2.0° in-to-out ± 1.0°)"), data)
        // Measured on this shot only, so there's no usual.
        XCTAssertTrue(data.contains("- Strike toe/heel: 6.0 mm toward the toe\n"), data)
        XCTAssertTrue(data.contains("Not measured on this shot: club speed, ball speed,"), data)
        XCTAssertFalse(data.contains("secret-id"), "no TrackMan ids")
        XCTAssertFalse(data.contains("2026"), "no dates")
    }

    func testNothingToCompareWithSaysSo() {
        let data = ShotPrompt.practice(id: "x", shot: shot([.carry: 140 * m]), others: []).data
        XCTAssertTrue(data.contains("no other practice shots with this club"), data)
        XCTAssertFalse(data.lowercased().contains("usual"), data)
        let one = ShotPrompt.practice(id: "x", shot: shot([.carry: 140 * m]), others: [shot([.carry: 150 * m])]).data
        XCTAssertTrue(one.contains("- Carry: 140 yd (usual 150 yd)"), "one shot has no spread: \(one)")
    }

    func testAValueThatRoundsToZeroHasNoSide() {
        XCTAssertEqual(ShotPrompt.describe(-0.04, .faceAngle), "0.0°")
        XCTAssertEqual(ShotPrompt.describe(-0.06, .faceAngle), "0.1° closed")
        XCTAssertEqual(ShotPrompt.describe(3.2, .attackAngle), "3.2° up")
        XCTAssertEqual(ShotPrompt.describe(1.418, .smashFactor), "1.42")
        XCTAssertEqual(ShotPrompt.describe(6120.4, .spinRate), "6120 rpm")
    }

    private var hole: Scorecard.Hole {
        Scorecard.Hole(holeNumber: 4, par: 4, distance: 400 * m, grossScore: 4, putts: 2, shots: [
            // Out of order, as TrackMan may send them.
            .init(shotNumber: 2, club: "7Iron", launchLie: "Fairway", finalLie: "Green",
                  measurement: .init(ballSpeed: 50, carry: 145 * m, total: 150 * m, distanceFromPin: 8 * m)),
            .init(shotNumber: 1, club: "Driver", launchLie: "Tee", finalLie: "Fairway",
                  measurement: .init(carry: 230 * m, total: 245 * m, distanceFromPin: 155 * m)),
            .init(shotNumber: 3, club: "Putter", launchLie: "Green", finalLie: "Green", measurement: .init(distanceFromPin: 1 * m)),
            .init(shotNumber: 4, club: "Putter", launchLie: "Green", finalLie: "Hole", measurement: .init(distanceFromPin: 0)),
        ])
    }

    func testCourseShotSaysWhereItWasHitFromAndFinished() throws {
        let data = try XCTUnwrap(ShotPrompt.course(id: "x", hole: hole, index: 1, others: [])).data
        XCTAssertTrue(data.contains("7 Iron, shot 2 on a par 4 of 400 yd, played in a round."), data)
        XCTAssertTrue(data.contains("Hit from: fairway, about 155 yd from the pin."), data)
        XCTAssertTrue(data.contains("Finished: green, about 24 ft from the pin."), data)
        XCTAssertTrue(data.contains("- Total: 150 yd"), data)
        XCTAssertTrue(data.contains("I have no practice shots with this club"), data)
        let last = try XCTUnwrap(ShotPrompt.course(id: "x", hole: hole, index: 3, others: [])).data
        XCTAssertTrue(last.contains("Finished: in the hole."), last)
        XCTAssertNil(ShotPrompt.course(id: "x", hole: hole, index: 4, others: []))
    }

    /// A hole with no length has no map, so no distances to the pin.
    func testCourseShotWithoutAHoleLength() throws {
        let bare = Scorecard.Hole(holeNumber: 1, par: nil, grossScore: nil,
                                  shots: [.init(shotNumber: nil, club: nil, launchLie: nil, finalLie: "LIGHT_ROUGH", total: 100 * m)])
        let data = try XCTUnwrap(ShotPrompt.course(id: "x", hole: bare, index: 0, others: [])).data
        XCTAssertTrue(data.contains("Club not recorded, shot 1 on a hole, played in a round."), data)
        XCTAssertTrue(data.contains("Finished: light rough."), data)
        XCTAssertFalse(data.contains("from the pin"), data)
        XCTAssertTrue(data.contains("- Total: 100 yd"), data)
    }

    func testEveryTemplateCarriesTheSameData() {
        let draft = ShotPrompt.practice(id: "x", shot: shot([.carry: 140 * m]), others: [])
        XCTAssertEqual(draft.templates.count, 3)
        for template in draft.templates {
            XCTAssertTrue(draft.text(template).hasPrefix(template.request))
            XCTAssertTrue(draft.text(template).hasSuffix(draft.data))
        }
    }
}
