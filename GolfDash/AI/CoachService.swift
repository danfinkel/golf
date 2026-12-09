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

/// One line of the conversation, as the ask-coach function takes it.
struct CoachMessage: Codable, Equatable, Identifiable {
    enum Role: String, Codable { case user, assistant }
    let role: Role
    let content: String
    var id = UUID()

    enum CodingKeys: String, CodingKey { case role, content }
}

/// Asks Claude about one round or practice session through the ask-coach
/// Supabase Edge Function, which holds the API key and enforces each
/// user's daily and monthly caps.
enum CoachService {
    struct Reply: Decodable {
        let answer: String
        let questionsLeftToday: Int?
    }

    enum Failure: LocalizedError {
        case signedOut
        case unavailable
        case server(String)

        var errorDescription: String? {
            switch self {
            case .signedOut: return "Sign in on the Feed tab to ask the coach."
            case .unavailable: return "Ask the coach isn't set up yet."
            case .server(let message): return message
            }
        }
    }

    private struct Request: Encodable {
        let subject: String
        let context: String
        let messages: [CoachMessage]
    }

    private struct ErrorBody: Decodable {
        let error: String?
        let message: String?
    }

    static func ask(client: SupabaseClient?, subject: String, context: String,
                    messages: [CoachMessage]) async throws -> Reply {
        guard let client else { throw Failure.unavailable }
        guard (try? await client.auth.session) != nil else { throw Failure.signedOut }
        do {
            return try await client.functions.invoke(
                "ask-coach",
                options: FunctionInvokeOptions(
                    query: [],
                    body: Request(subject: subject, context: context, messages: messages),
                    timeoutInterval: 90))
        } catch FunctionsError.httpError(let code, let data) {
            let body = try? JSONDecoder().decode(ErrorBody.self, from: data)
            if code == 401 { throw Failure.signedOut }
            if code == 404 { throw Failure.unavailable }
            throw Failure.server(body?.message ?? "The coach couldn't answer just now (error \(code)).")
        }
    }

    // MARK: - Context

    /// The summary sent with every question, and questions to suggest.
    @MainActor
    static func context(for subject: CoachSubject, in modelContext: ModelContext) -> (text: String, suggestions: [String]) {
        switch subject {
        case .round(let round):
            let all = (try? modelContext.fetch(FetchDescriptor<StoredRound>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
            let others = all.filter { $0.isFinished && $0.id != round.id }
            // The rounds before this one, so an old round is compared with
            // how the player was playing then; recent rounds if too few.
            let before = others.filter { $0.date < round.date }.prefix(CoachContext.baselineRounds)
            let baseline = before.count >= 3 ? Array(before) : Array(others.prefix(CoachContext.baselineRounds))
            let facts = round.facts
            return (CoachContext.round(facts, baseline: baseline.map(\.facts)),
                    CoachContext.suggestedQuestions(forRound: facts))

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
            return (CoachContext.practice(kind: session.kind ?? session.typename, date: session.date,
                                          shots: records, baseline: recent.map(\.record)),
                    CoachContext.suggestedQuestions(forPracticeClubs: clubs))
        }
    }
}
