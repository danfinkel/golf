import Foundation
import TrackManKit
#if canImport(FoundationModels)
import FoundationModels
#endif

/// "Ask the coach" on Apple's larger model, which runs on Apple's servers
/// (Private Cloud Compute, iOS 27). It takes in the whole summary and may use
/// the lookups. The model on the iPhone answers whenever this one can't.
///
/// Apple grants access per developer account. Without the entitlement, other
/// developers report that using the model stops the app with a fatal error
/// that can't be caught, so nothing here touches it unless
/// `APPLE_CLOUD_COACH_ENABLED` is YES. See docs/app-store/apple-cloud-coach.md.
enum AppleCloudCoach {
    /// The player's own switch, in Settings. On unless they turn it off.
    static let storageKey = "coachUsesAppleCloud"

    /// This build may use the model and this iPhone's iOS has it.
    static var isOffered: Bool {
        #if compiler(>=6.4) && canImport(FoundationModels)
        if #available(iOS 27, *) { return SocialConfig.appleCloudCoachEnabled }
        #endif
        return false
    }

    /// The player hasn't switched it off.
    static var isSwitchedOn: Bool {
        UserDefaults.standard.object(forKey: storageKey) as? Bool ?? true
    }

    enum Outcome: Equatable {
        case answer(OnDeviceAI.CoachAnswer)
        /// The model declined the question; asking the smaller one won't help.
        case declined
        /// Ask the model on the iPhone. The reason is shown to the player,
        /// and is nil when there is nothing to explain.
        case useOnDevice(String?)
    }

    /// Answers the last question in `messages`, or says why it can't.
    /// Throws only when the task was cancelled.
    static func ask(context: String, data: CoachData?, messages: [CoachMessage]) async throws -> Outcome {
        guard isOffered, isSwitchedOn else { return .useOnDevice(nil) }
        #if compiler(>=6.4) && canImport(FoundationModels)
        if #available(iOS 27, *) {
            let model = PrivateCloudComputeLanguageModel()
            guard model.isAvailable else { return .useOnDevice(Reason.unavailable) }
            guard !model.quotaUsage.isLimitReached else { return .useOnDevice(Reason.limit) }
            await data?.startQuestion()
            let today = data == nil ? nil : CoachLookups.isoDay(Date())
            let instructions = OnDeviceAI.roundCoachInstructions(summary: context, today: today, wordLimit: 180)
            let session = LanguageModelSession(model: model, tools: data?.tools ?? [], instructions: { instructions })
            do {
                let response = try await session.respond(
                    to: OnDeviceAI.coachPrompt(messages, turns: messages.count, charactersPerTurn: 2_000),
                    contextOptions: ContextOptions(reasoningLevel: .moderate)
                )
                let text = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return .useOnDevice(Reason.unavailable) }
                return .answer(.init(text: text, lookedUp: await data?.lookedUp ?? []))
            } catch {
                try Task.checkCancellation()
                if OnDeviceAI.isDeclined(error) { return .declined }
                if let error = error as? PrivateCloudComputeLanguageModel.Error {
                    if case .quotaLimitReached = error { return .useOnDevice(Reason.limit) }
                    if case .networkFailure = error { return .useOnDevice(Reason.offline) }
                }
                return .useOnDevice(Reason.unavailable)
            }
        }
        #endif
        return .useOnDevice(nil)
    }

    private enum Reason {
        static let limit = "Answered on this iPhone: you've reached today's limit for Apple's cloud model."
        static let offline = "Answered on this iPhone: Apple's cloud model couldn't be reached."
        static let unavailable = "Answered on this iPhone: Apple's cloud model isn't available right now."
    }
}
