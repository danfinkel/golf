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

    /// With the player's switch off, or in a build without the cloud model,
    /// nothing goes to Apple's servers.
    func testSwitchedOffTheCloudModelIsLeftAlone() async throws {
        let saved = UserDefaults.standard.object(forKey: AppleCloudCoach.storageKey)
        defer { UserDefaults.standard.set(saved, forKey: AppleCloudCoach.storageKey) }
        UserDefaults.standard.set(false, forKey: AppleCloudCoach.storageKey)
        let outcome = try await AppleCloudCoach.ask(context: "Score 80.", data: nil, messages: [chat[0]])
        XCTAssertEqual(outcome, .useOnDevice(nil))
    }
}
