import Foundation
import Supabase
import SwiftData
import TrackManKit

/// What the coach is asked about.
enum CoachSubject {
    case round(StoredRound)
    case session(StoredActivity)

    var kind: String {
        switch self {
        case .round: return "round"
        case .session: return "practice"
        }
    }

    var noun: String {
        switch self {
        case .round: return "round"
        case .session: return "session"
        }
    }
}

/// Which model answers "Ask the coach". Chosen in Settings or the chat.
enum CoachProvider: String, CaseIterable, Identifiable {
    /// Apple Intelligence: free, private, no sign-in. The model on this
    /// iPhone (iOS 26), or Apple's cloud model first where that's offered.
    case onDevice
    /// Google Gemini's free tier, through the ask-coach Edge Function.
    case gemini

    static let storageKey = "coachProvider"
    static let defaultValue = CoachProvider.onDevice

    /// The coaches this build offers.
    static var offered: [CoachProvider] { SocialConfig.geminiEnabled ? allCases : [.onDevice] }

    /// The saved choice, or the iPhone's own when this build doesn't offer it.
    static func chosen(_ raw: String) -> CoachProvider {
        guard let choice = CoachProvider(rawValue: raw), offered.contains(choice) else { return defaultValue }
        return choice
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .onDevice: return AppleCloudCoach.isOffered ? "Apple Intelligence" : "On this iPhone"
        case .gemini: return "Google Gemini"
        }
    }

    var detail: String {
        switch self {
        case .onDevice where AppleCloudCoach.isOffered:
            return AppleCloudCoach.isSwitchedOn
                ? "Your question, this summary and anything the coach looks up go to Apple's cloud model. Apple says it can't see them and doesn't keep them. This iPhone answers when you're offline or over Apple's daily limit."
                : "Runs on this iPhone. Free and private: nothing leaves your phone."
        case .onDevice:
            return "Apple Intelligence. Free and private: nothing leaves your phone. Needs iOS 26."
        case .gemini:
            return "Google's free tier. Sends the summary to Google, which may use it to improve its products. Needs the Feed tab's sign-in."
        }
    }

    /// Uses the Edge Function, so it needs the Supabase sign-in.
    var needsSignIn: Bool { self == .gemini }

    /// Sends data off the phone to a third-party AI, so it needs the
    /// player's permission first (App Store guideline 5.1.2(i)).
    var needsConsent: Bool { self == .gemini }
}

/// The player's permission to send round and session summaries, and the
/// names and scorecards of courses they look up, to Google Gemini. Asked once, before the first question goes to Gemini, and
/// withdrawn from Settings. Bump `currentVersion` when what is sent or who
/// receives it changes, so everyone is asked again.
enum GeminiConsent {
    static let storageKey = "geminiConsentVersion"
    /// 2 added course overviews (a course's name and scorecard).
    static let currentVersion = 2

    static func isGranted(_ stored: Int) -> Bool { SocialConfig.geminiEnabled && stored >= currentVersion }

    static var isGranted: Bool { isGranted(UserDefaults.standard.integer(forKey: storageKey)) }
}

/// One line of the conversation, as the ask-coach function takes it.
struct CoachMessage: Codable, Equatable, Identifiable {
    enum Role: String, Codable { case user, assistant }
    let role: Role
    let content: String
    var id = UUID()
    /// Shown under an answer: why the iPhone's model gave it, or what the
    /// coach looked up.
    var note: String?

    enum CodingKeys: String, CodingKey { case role, content }
}

/// Asks the coach about one round or practice session: on the phone with
/// Apple Intelligence, or through the ask-coach Supabase Edge Function,
/// which holds the Gemini key and enforces each user's daily cap.
enum CoachService {
    struct Reply: Decodable {
        let answer: String
        let questionsLeftToday: Int?
        var note: String?
    }

    enum Failure: LocalizedError {
        case signedOut
        case unavailable
        case needsConsent
        case server(String)

        var errorDescription: String? {
            switch self {
            case .signedOut: return "Sign in on the Feed tab to ask the coach."
            case .needsConsent: return "Allow sending this summary to Google Gemini first, or pick On this iPhone."
            case .unavailable: return "Ask the coach isn't set up yet."
            case .server(let message): return message
            }
        }
    }

    private struct Request: Encodable {
        let provider: String
        let subject: String
        let context: String
        let messages: [CoachMessage]
    }

    private struct ErrorBody: Decodable {
        let error: String?
        let message: String?
    }

    /// Asks `provider`. `context` is the full summary; `compactContext` is
    /// the shorter one for the model on the iPhone. `data` is what Apple's
    /// models may look up; Gemini gets the summary only.
    static func ask(provider: CoachProvider, client: SupabaseClient?, subject: String, context: String,
                    compactContext: String, data: CoachData?, messages: [CoachMessage]) async throws -> Reply {
        if provider == .onDevice {
            switch try await AppleCloudCoach.ask(context: context, data: data, messages: messages) {
            case .answer(let answer):
                return Reply(answer: answer.text, questionsLeftToday: nil, note: CoachData.note(for: answer.lookedUp))
            case .declined:
                throw Failure.server("The coach wouldn't answer that one. Try rephrasing.")
            case .useOnDevice(let reason):
                let answer = try await OnDeviceAI.askCoach(context: compactContext, data: data, messages: messages)
                let notes = [reason, CoachData.note(for: answer.lookedUp)].compactMap { $0 }
                return Reply(answer: answer.text, questionsLeftToday: nil, note: notes.isEmpty ? nil : notes.joined(separator: "\n"))
            }
        }
        // Nothing goes to a third-party AI without the player's permission.
        if provider.needsConsent && !GeminiConsent.isGranted { throw Failure.needsConsent }
        guard let client else { throw Failure.unavailable }
        guard (try? await client.auth.session) != nil else { throw Failure.signedOut }
        do {
            return try await client.functions.invoke(
                "ask-coach",
                options: FunctionInvokeOptions(
                    query: [],
                    body: Request(provider: provider.rawValue, subject: subject, context: context, messages: messages),
                    timeoutInterval: 60))
        } catch FunctionsError.httpError(let code, let data) {
            let body = try? JSONDecoder().decode(ErrorBody.self, from: data)
            if code == 401 { throw Failure.signedOut }
            if code == 404 { throw Failure.unavailable }
            throw Failure.server(body?.message ?? "The coach couldn't answer just now (error \(code)).")
        }
    }

    // MARK: - Context

    struct Context {
        let full: String
        let compact: String
        let suggestions: [String]
    }

    /// The summary sent with every question (full and compact), and
    /// questions to suggest.
    @MainActor
    static func context(for subject: CoachSubject, in modelContext: ModelContext) -> Context {
        switch subject {
        case .round(let round):
            let all = (try? modelContext.fetch(FetchDescriptor<StoredRound>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
            let others = all.filter { $0.isFinished && $0.id != round.id }
            // The rounds before this one, so an old round is compared with
            // how the player was playing then; recent rounds if too few.
            let before = others.filter { $0.date < round.date }.prefix(CoachContext.baselineRounds)
            let baseline = before.count >= 3 ? Array(before) : Array(others.prefix(CoachContext.baselineRounds))
            let facts = round.facts
            let baselineFacts = baseline.map(\.facts)
            return Context(full: CoachContext.round(facts, baseline: baselineFacts),
                           compact: CoachContext.round(facts, baseline: baselineFacts, compact: true),
                           suggestions: CoachContext.suggestedQuestions(forRound: facts))

        case .session(let session):
            let id = session.id
            let shots = (try? modelContext.fetch(FetchDescriptor<StoredShot>(
                predicate: #Predicate { $0.activityID == id }))) ?? []
            let end = session.date.addingTimeInterval(24 * 3600)
            let start = session.date.addingTimeInterval(-Double(CoachContext.baselineDays) * 24 * 3600)
            let recent = (try? modelContext.fetch(FetchDescriptor<StoredShot>(
                predicate: #Predicate { $0.date >= start && $0.date <= end && $0.activityID != id }))) ?? []
            let records = shots.map(\.record)
            let clubs = Dictionary(grouping: records, by: \.club).sorted { $0.value.count > $1.value.count }.map(\.key)
            let kind = session.label
            let baseline = recent.map(\.record)
            return Context(full: CoachContext.practice(kind: kind, date: session.date, shots: records, baseline: baseline),
                           compact: CoachContext.practice(kind: kind, date: session.date, shots: records,
                                                          baseline: baseline, compact: true),
                           suggestions: CoachContext.suggestedQuestions(forPracticeClubs: clubs))
        }
    }
}
