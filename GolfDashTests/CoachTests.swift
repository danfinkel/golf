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

    /// While the switch is off, the cloud model must never be touched: it
    /// would crash the app.
    func testCloudModelIsLeftAloneWhileSwitchedOff() async throws {
        try XCTSkipIf(SocialConfig.appleCloudCoachEnabled, "The cloud model is on in this build")
        XCTAssertFalse(AppleCloudCoach.isOffered)
        let outcome = try await AppleCloudCoach.ask(context: "Score 80.", messages: [chat[0]])
        XCTAssertEqual(outcome, .useOnDevice(nil))
    }
}
