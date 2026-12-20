import Combine
import Foundation
import Supabase
import TrackManKit

/// Where a course overview's facts came from: its Wikipedia article or
/// its OpenStreetMap place.
struct CourseSource: Codable, Equatable, Hashable {
    let title: String
    let uri: String
}

/// A course overview written on the server from Wikipedia and
/// OpenStreetMap facts, shared by everyone who plays the course.
struct CourseWebOverview: Codable, Equatable {
    /// Nil when no facts were found for this course.
    let overview: String?
    let sources: [CourseSource]
    let fetchedAt: Date
}

/// One course's summary, shared by every round played there.
struct CourseSummaryEntry: Codable, Equatable {
    /// Holes the summary was written from; a later round with more holes
    /// (18 after a 9) writes it again.
    var holes: Int
    var text: String
    /// True when Apple Intelligence reworded the code-written lines.
    var reworded: Bool
    var web: CourseWebOverview?
}

/// Course summaries, keyed by course, saved on this iPhone so each course is
/// written once and every round there shows the same text.
@MainActor
final class CourseSummaryStore: ObservableObject {
    static let shared = CourseSummaryStore()

    @Published private(set) var entries: [String: CourseSummaryEntry]
    private let url: URL?

    init(fileName: String = "course-summaries.json") {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        url = folder?.appendingPathComponent(fileName)
        if let url, let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([String: CourseSummaryEntry].self, from: data) {
            entries = saved
        } else {
            entries = [:]
        }
    }

    func entry(for key: String) -> CourseSummaryEntry? { entries[key] }

    /// Saves a course's summary text, keeping any web overview.
    func saveText(_ text: String, reworded: Bool, holes: Int, for key: String) {
        entries[key] = CourseSummaryEntry(holes: holes, text: text, reworded: reworded, web: entries[key]?.web)
        persist()
    }

    func saveWeb(_ web: CourseWebOverview, for key: String) {
        guard var entry = entries[key] else { return }
        entry.web = web
        entries[key] = entry
        persist()
    }

    /// Forgets every web overview, for when Gemini consent is withdrawn.
    func removeWebOverviews() {
        for key in entries.keys { entries[key]?.web = nil }
        persist()
    }

    private func persist() {
        guard let url else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }
}

/// Gets a course's overview from the course-overview Supabase Edge
/// Function. The server writes each course's overview once, from Wikipedia
/// and OpenStreetMap, and shares it with every player; only the first
/// request for a course counts against the daily AI limit.
enum CourseOverviewService {
    private struct Request: Encodable {
        let course: String
        let scorecard: String
    }

    private struct Reply: Decodable {
        let overview: String?
        let sources: [CourseSource]?
    }

    private struct ErrorBody: Decodable {
        let message: String?
    }

    static func lookUp(_ profile: CourseProfile, client: SupabaseClient?) async throws -> CourseWebOverview {
        if !GeminiConsent.isGranted { throw CoachService.Failure.needsConsent }
        guard let client else { throw CoachService.Failure.unavailable }
        guard (try? await client.auth.session) != nil else { throw CoachService.Failure.signedOut }
        do {
            let reply: Reply = try await client.functions.invoke(
                "course-overview",
                options: FunctionInvokeOptions(
                    query: [],
                    body: Request(course: profile.name, scorecard: profile.scorecardText),
                    timeoutInterval: 60))
            let text = reply.overview?.trimmingCharacters(in: .whitespacesAndNewlines)
            return CourseWebOverview(overview: text?.isEmpty == false ? text : nil,
                                     sources: reply.sources ?? [],
                                     fetchedAt: Date())
        } catch FunctionsError.httpError(let code, let data) {
            let body = try? JSONDecoder().decode(ErrorBody.self, from: data)
            if code == 401 { throw CoachService.Failure.signedOut }
            if code == 404 { throw CoachService.Failure.server("Course lookup isn't set up on the server yet.") }
            throw CoachService.Failure.server(body?.message ?? "Couldn't look this course up just now (error \(code)).")
        }
    }
}
