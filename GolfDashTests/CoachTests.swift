import SwiftData
import TrackManKit
import XCTest
@testable import GolfDash

final class CoachTests: XCTestCase {
    private let chat = [
        CoachMessage(role: .user, content: "How was my driving?"),
        CoachMessage(role: .assistant, content: "Longer than usual, but left."),
        CoachMessage(role: .user, content: "Why left?"),
    ]

    func testFirstQuestionIsSentAsTyped() {
        XCTAssertEqual(OnDeviceAI.coachPrompt([chat[0]], turns: 4, charactersPerTurn: 400), "How was my driving?")
    }

    func testFollowUpCarriesEarlierTurnsCutToLength() {
        let prompt = OnDeviceAI.coachPrompt(chat, turns: 1, charactersPerTurn: 6)
        XCTAssertEqual(prompt, "Earlier in this chat:\nCoach: Longer\n\nGolfer's question: Why left?")
    }

    /// Without tools, the coach mustn't be told it has some.
    func testInstructionsMentionToolsOnlyWithLookups() {
        XCTAssertFalse(OnDeviceAI.roundCoachInstructions(summary: "Score 80.").contains("tool"))
        let withTools = OnDeviceAI.roundCoachInstructions(summary: "Score 80.", today: "2026-12-26")
        XCTAssertTrue(withTools.contains("Today is 2026-12-26."))
        XCTAssertTrue(withTools.contains("call a tool"))
        XCTAssertTrue(withTools.hasSuffix("Score 80."))
    }

    /// The coach's lookups read the app's own store, leave out unfinished
    /// rounds, and say what was looked up.
    @MainActor
    func testLookupsReadTheStore() async throws {
        let schema = Schema(versionedSchema: AppSchemaV3.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let context = container.mainContext
        let date = Date(timeIntervalSince1970: 1_797_000_000)
        for (id, course, done) in [("a", "Pine Hills", true), ("b", "Left Early", false)] {
            let round = StoredRound(id: id, date: date)
            round.courseName = course
            round.isCompleted = done
            round.holesPlayed = done ? 18 : 4
            round.grossScore = done ? 84 : 20
            context.insert(round)
        }
        let stroke = try JSONDecoder().decode(Stroke.self, from: Data(#"{"club":"7Iron","measurement":{"carry":140}}"#.utf8))
        context.insert(StoredShot(activityID: "s", index: 0, sessionDate: date, stroke: stroke))
        try context.save()

        let data = CoachData(container: container)
        let rounds = await data.look(up: .rounds) { $0.findRounds(course: "", from: "", to: "", count: 0) }
        XCTAssertTrue(rounds.contains("Pine Hills, 18 holes, score 84"), rounds)
        XCTAssertFalse(rounds.contains("Left Early"), rounds)
        let practice = await data.look(up: .practice) { $0.practice(club: "7 iron", metric: "all", from: "", to: "") }
        XCTAssertTrue(practice.contains("Carry: 153 yd"), practice)

        let lookedUp = await data.lookedUp
        XCTAssertEqual(CoachData.note(for: lookedUp), "Looked up: your rounds, your practice")
        await data.startQuestion()
        let afterwards = await data.lookedUp
        XCTAssertNil(CoachData.note(for: afterwards))
    }

    /// A shot's prompt compares it with the same club's practice shots from
    /// the 90 days before, and not with itself or later ones.
    @MainActor
    func testShotPromptComparesWithEarlierPractice() throws {
        let schema = Schema(versionedSchema: AppSchemaV3.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let context = container.mainContext
        let date = Date(timeIntervalSince1970: 1_797_000_000)
        func add(_ id: String, _ club: String, carry: Double, daysLater: Double) throws -> StoredShot {
            let json = #"{"club":"\#(club)","measurement":{"carry":\#(carry)}}"#
            let stroke = try JSONDecoder().decode(Stroke.self, from: Data(json.utf8))
            let shot = StoredShot(activityID: id, index: 0, sessionDate: date.addingTimeInterval(daysLater * 24 * 3600), stroke: stroke)
            context.insert(shot)
            return shot
        }
        let shot = try add("today", "7Iron", carry: 140, daysLater: 0)
        _ = try add("last week", "7Iron", carry: 150, daysLater: -7)
        _ = try add("long ago", "7Iron", carry: 50, daysLater: -200)
        _ = try add("later", "7Iron", carry: 60, daysLater: 30)
        _ = try add("other club", "8Iron", carry: 70, daysLater: -7)
        try context.save()

        let practice = try XCTUnwrap(PromptSubject.practiceShot(shot).draft(in: context)).data
        XCTAssertTrue(practice.contains("- Carry: 153 yd (usual 164 yd)"), practice)

        let hole = Scorecard.Hole(holeNumber: 1, par: 3, distance: 150, grossScore: 3,
                                  shots: [.init(shotNumber: 1, club: "7Iron", launchLie: "Tee", measurement: .init(carry: 145))])
        let course = try XCTUnwrap(PromptSubject.holeShot(hole: hole, index: 0, playedOn: date).draft(in: context)).data
        XCTAssertTrue(course.contains("average of my 2 practice shots"), course)
        XCTAssertNil(PromptSubject.holeShot(hole: hole, index: 1, playedOn: date).draft(in: context))
    }
}
