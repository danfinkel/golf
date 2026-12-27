import Foundation
import Observation
import TrackManKit
#if canImport(FoundationModels)
import FoundationModels
#endif

/// The deep dive's on-device language model (Apple Intelligence, iOS 26).
/// Code computes every number; the model only explains them, or picks which
/// analyses to run for a typed question. Older systems see the code-only
/// report, which is complete without it.
enum OnDeviceAI {
    enum Status: Equatable {
        case available
        case unavailable(String)
    }

    /// The model's written take on a preset report.
    struct Writeup: Equatable {
        let headline: String
        let summary: String
        let tips: [String]
    }

    /// The answer to a typed question, with charts the app computed.
    struct Answer: Equatable {
        let headline: String
        let explanation: String
        let tips: [String]
        let charts: [DeepDiveChart]
    }

    enum Failure: LocalizedError {
        case unavailable(String)
        var errorDescription: String? {
            switch self { case .unavailable(let reason): return reason }
        }
    }

    static var status: Status {
        #if canImport(FoundationModels)
        if #available(iOS 26, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return .available
            case .unavailable(.deviceNotEligible):
                return .unavailable("This iPhone doesn't support Apple Intelligence.")
            case .unavailable(.appleIntelligenceNotEnabled):
                return .unavailable("Turn on Apple Intelligence in Settings to get written analysis.")
            case .unavailable(.modelNotReady):
                return .unavailable("Apple Intelligence is still downloading. Try again in a little while.")
            case .unavailable:
                return .unavailable("Apple Intelligence isn't available right now.")
            @unknown default:
                return .unavailable("Apple Intelligence isn't available right now.")
            }
        }
        #endif
        return .unavailable("Written analysis needs iOS 26 with Apple Intelligence.")
    }

    static var isAvailable: Bool { status == .available }

    /// False when this iPhone or its iOS can't run the model at all. True
    /// when it only has to be turned on or finish downloading.
    static var isSupported: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26, *) {
            if case .unavailable(.deviceNotEligible) = SystemLanguageModel.default.availability { return false }
            return true
        }
        #endif
        return false
    }

    static let coachInstructions = """
    You are a golf coach reading TrackMan launch monitor data for one golfer. \
    Use only the numbers you are given or that your tools return. Never invent a number. \
    Sign conventions for a right-handed golfer: positive club path is in-to-out, negative is out-to-in; \
    positive face angle, face to path and spin axis mean open, right or fade/slice; negative means closed, left or draw/hook. \
    Strike toe/heel: positive is toward the toe. Speak to the golfer as "you", plainly and briefly, without hype.
    """

    /// The coach's standing instructions for a set of shots: who it is, what
    /// the shots are, and how to use the analysis tools.
    static func instructions(kit: ShotToolkit, club: String?, recap: String? = nil) -> String {
        let focus = club.map { "The golfer picked \(ClubMetrics.label($0)) (club id \($0)); use it unless the question names another club." } ?? ""
        var text = """
        \(coachInstructions)
        You are discussing these shots: \(kit.overview)
        \(focus)
        Call the tools to get numbers before answering a question. Use metric ids and club ids exactly as listed, or "all" for every club.
        Ask for at most two charts that show the evidence for your answer.
        """
        if let recap, !recap.isEmpty {
            text += "\nEarlier in this conversation:\n\(recap)"
        }
        return text
    }

    /// A model session for one conversation about these shots, or nil when
    /// the model isn't available. Typed as `AnyObject` so callers needn't be
    /// gated on iOS 26; it is a `LanguageModelSession`.
    static func makeSession(kit: ShotToolkit, club: String?, recap: String? = nil) -> AnyObject? {
        #if canImport(FoundationModels)
        if #available(iOS 26, *), isAvailable {
            return LanguageModelSession(
                tools: [StatsTool(kit: kit), RelationshipTool(kit: kit), TrendTool(kit: kit)],
                instructions: instructions(kit: kit, club: club, recap: recap)
            )
        }
        #endif
        return nil
    }

    /// The opening read of a preset report, as the first turn of `session`.
    static func writeup(for report: DeepDiveReport, in session: AnyObject?) async throws -> Writeup {
        #if canImport(FoundationModels)
        if #available(iOS 26, *), let session = session as? LanguageModelSession {
            let club = report.club.map(ClubMetrics.label) ?? "all clubs"
            let prompt = """
            Study: \(report.topic.title) with \(club), \(report.shotCount) shots over \(report.sessionCount) sessions.
            Facts:
            \(report.facts.map { "- \($0)" }.joined(separator: "\n"))
            Write a short analysis of these facts and what to practice.
            """
            let response = try await session.respond(to: prompt, generating: GeneratedWriteup.self)
            let content = response.content
            return Writeup(headline: content.headline, summary: content.summary, tips: content.practiceTips)
        }
        #endif
        throw Failure.unavailable(statusMessage)
    }

    /// A short note on one graded run of a practice routine, written from
    /// the facts the grader computed. No tools: every number is in the facts.
    static func routineNote(routine: String, facts: [String], history: String?) async throws -> Writeup {
        #if canImport(FoundationModels)
        if #available(iOS 26, *), isAvailable {
            let session = LanguageModelSession(instructions: coachInstructions)
            var prompt = """
            The golfer ran their practice routine "\(routine)". Each drill has targets; a shot hits when it meets them.
            Facts:
            \(facts.map { "- \($0)" }.joined(separator: "\n"))
            """
            if let history, !history.isEmpty { prompt += "\nEarlier runs of this routine: \(history)" }
            prompt += "\nWrite a short note: what went well, the main miss, and what to work on next session."
            let response = try await session.respond(to: prompt, generating: GeneratedWriteup.self)
            let content = response.content
            return Writeup(headline: content.headline, summary: content.summary, tips: content.practiceTips)
        }
        #endif
        throw Failure.unavailable(statusMessage)
    }

    /// A question (or follow-up) in `session`, answered with the tools.
    static func answer(_ question: String, kit: ShotToolkit, in session: AnyObject?) async throws -> Answer {
        #if canImport(FoundationModels)
        if #available(iOS 26, *), let session = session as? LanguageModelSession {
            let response = try await session.respond(to: question, generating: GeneratedAnswer.self)
            let content = response.content
            var charts: [DeepDiveChart] = []
            for plan in content.charts.prefix(2) {
                guard let chart = kit.chart(kind: plan.kind, metric: plan.metric, second: plan.secondMetric, club: plan.club),
                      !charts.contains(where: { $0.title == chart.title }) else { continue }
                charts.append(chart)
            }
            return Answer(headline: content.headline, explanation: content.explanation, tips: content.practiceTips, charts: charts)
        }
        #endif
        throw Failure.unavailable(statusMessage)
    }

    /// True when the conversation has outgrown the model's context window,
    /// so it should start a fresh session from a recap.
    static func isContextFull(_ error: Error) -> Bool {
        #if compiler(>=6.4) && canImport(FoundationModels)
        // Apps built with Xcode 27 get this error on iOS 27, not GenerationError.
        if #available(iOS 27, *), let error = error as? LanguageModelError,
           case .contextSizeExceeded = error {
            return true
        }
        #endif
        #if canImport(FoundationModels)
        if #available(iOS 26, *), let error = error as? LanguageModelSession.GenerationError,
           case .exceededContextWindowSize = error {
            return true
        }
        #endif
        return false
    }

    /// True when the model refused the question, or its safety filter did.
    static func isDeclined(_ error: Error) -> Bool {
        #if compiler(>=6.4) && canImport(FoundationModels)
        if #available(iOS 27, *), let error = error as? LanguageModelError {
            if case .guardrailViolation = error { return true }
            if case .refusal = error { return true }
        }
        #endif
        #if canImport(FoundationModels)
        if #available(iOS 26, *), let error = error as? LanguageModelSession.GenerationError {
            if case .guardrailViolation = error { return true }
            if case .refusal = error { return true }
        }
        #endif
        return false
    }

    private static var statusMessage: String {
        if case .unavailable(let reason) = status { return reason }
        return "Apple Intelligence isn't available right now."
    }
}

/// A conversation with the coach about one set of shots: the opening read
/// of a preset study (or the answer to a typed question), then follow-ups in
/// the same model session, so "why?" and "what should I practice?" build on
/// what it already said.
@MainActor
@Observable
final class CoachChat {
    enum Opening {
        case writeup(DeepDiveReport)
        case question(String)
    }

    struct Turn: Identifiable, Equatable {
        let id = UUID()
        let question: String
        var answer: OnDeviceAI.Answer?
        var error: String?
    }

    private(set) var writeup: OnDeviceAI.Writeup?
    private(set) var openingError: String?
    private(set) var turns: [Turn] = []
    private(set) var isResponding = false

    private let opening: Opening
    private let kit: ShotToolkit
    private let club: String?
    private var started = false
    @ObservationIgnored private var session: AnyObject?

    init(opening: Opening, shots: [ShotRecord], club: String?) {
        self.opening = opening
        self.kit = ShotToolkit(shots: shots)
        self.club = club
    }

    /// Follow-ups can be asked once the opening is in.
    var isReady: Bool {
        switch opening {
        case .writeup: return writeup != nil
        case .question: return turns.first.map { $0.answer != nil || $0.error != nil } ?? false
        }
    }

    /// Questions offered as one-tap buttons before the person types.
    var suggestions: [String] {
        switch opening {
        case .writeup(let report):
            switch report.topic {
            case .path: return ["Why is my path like this?", "What drill fixes it?", "Is it getting better?"]
            case .speed: return ["How do I gain speed?", "Is my smash good?", "Has my speed changed?"]
            case .strike: return ["What causes my miss?", "What drill helps strike?", "How much distance am I losing?"]
            case .shape: return ["Why does my ball curve?", "What drill straightens it?", "Is it getting better?"]
            }
        case .question:
            return ["Why?", "What drill should I try?", "Is it getting better?"]
        }
    }

    /// Writes the opening read, or answers the opening question. Runs once.
    func start() async {
        guard !started else { return }
        started = true
        session = OnDeviceAI.makeSession(kit: kit, club: club)
        switch opening {
        case .writeup(let report):
            isResponding = true
            defer { isResponding = false }
            do {
                writeup = try await OnDeviceAI.writeup(for: report, in: session)
            } catch {
                openingError = "Couldn't write this up: \(error.localizedDescription)"
            }
        case .question(let question):
            await ask(question)
        }
    }

    func ask(_ text: String) async {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isResponding else { return }
        if session == nil { session = OnDeviceAI.makeSession(kit: kit, club: club) }
        let turn = Turn(question: question)
        turns.append(turn)
        isResponding = true
        defer { isResponding = false }
        do {
            let answer: OnDeviceAI.Answer
            do {
                answer = try await OnDeviceAI.answer(question, kit: kit, in: session)
            } catch let error where OnDeviceAI.isContextFull(error) {
                // The on-device model holds only a short conversation. Start
                // a new session that knows the gist of this one, and retry.
                session = OnDeviceAI.makeSession(kit: kit, club: club, recap: recap(excluding: turn.id))
                answer = try await OnDeviceAI.answer(question, kit: kit, in: session)
            }
            update(turn.id) { $0.answer = answer }
        } catch {
            update(turn.id) { $0.error = error.localizedDescription }
        }
    }

    private func update(_ id: UUID, _ change: (inout Turn) -> Void) {
        guard let index = turns.firstIndex(where: { $0.id == id }) else { return }
        change(&turns[index])
    }

    /// A few lines on what has been said so far, for a fresh session.
    private func recap(excluding id: UUID) -> String {
        var lines: [String] = []
        if let writeup { lines.append("Your read: \(writeup.headline) \(writeup.summary)") }
        for turn in turns where turn.id != id {
            guard let answer = turn.answer else { continue }
            lines.append("Golfer asked: \(turn.question) You answered: \(answer.headline)")
        }
        return lines.suffix(4).joined(separator: "\n")
    }
}

#if canImport(FoundationModels)
@available(iOS 26, *)
@Generable
struct GeneratedWriteup {
    @Guide(description: "A headline of the single most important finding, under 12 words")
    var headline: String
    @Guide(description: "Two to four sentences explaining what the facts show and why it matters")
    var summary: String
    @Guide(description: "Specific things to work on in practice, each one sentence", .count(2...3))
    var practiceTips: [String]
}

@available(iOS 26, *)
@Generable
struct ChartPlan {
    @Guide(description: "histogram for one metric's spread, trend for change over sessions, scatter for how two metrics relate",
           .anyOf(["histogram", "trend", "scatter"]))
    var kind: String
    @Guide(description: "Metric id to chart (the y axis for a scatter)", .anyOf(ShotToolkit.metricIDs))
    var metric: String
    @Guide(description: "For a scatter, the metric id on the x axis; otherwise an empty string")
    var secondMetric: String
    @Guide(description: "Club id exactly as listed, or all")
    var club: String
}

@available(iOS 26, *)
@Generable
struct GeneratedAnswer {
    @Guide(description: "A direct one-sentence answer to the question")
    var headline: String
    @Guide(description: "Two to five sentences with the numbers from the tools that support the answer")
    var explanation: String
    @Guide(description: "Practice suggestions, each one sentence", .maximumCount(3))
    var practiceTips: [String]
    @Guide(description: "Charts that show the evidence", .maximumCount(2))
    var charts: [ChartPlan]
}

@available(iOS 26, *)
struct StatsTool: Tool {
    let kit: ShotToolkit
    let name = "describeMetric"
    let description = "Average, median, spread and range of one metric for one club or all clubs."

    @Generable
    struct Arguments {
        @Guide(description: "Metric id, for example carry or clubPath")
        var metric: String
        @Guide(description: "Club id, or all")
        var club: String
    }

    func call(arguments: Arguments) async throws -> String {
        kit.describe(metric: arguments.metric, club: arguments.club)
    }
}

@available(iOS 26, *)
struct RelationshipTool: Tool {
    let kit: ShotToolkit
    let name = "relateMetrics"
    let description = "How strongly one metric moves with another across shots: correlation and slope."

    @Generable
    struct Arguments {
        @Guide(description: "Metric id of the cause, for example faceToPath")
        var x: String
        @Guide(description: "Metric id of the effect, for example carrySide")
        var y: String
        @Guide(description: "Club id, or all")
        var club: String
    }

    func call(arguments: Arguments) async throws -> String {
        kit.relate(x: arguments.x, y: arguments.y, club: arguments.club)
    }
}

@available(iOS 26, *)
struct TrendTool: Tool {
    let kit: ShotToolkit
    let name = "metricBySession"
    let description = "One metric's average in each session, oldest first, to see change over time."

    @Generable
    struct Arguments {
        @Guide(description: "Metric id, for example clubSpeed")
        var metric: String
        @Guide(description: "Club id, or all")
        var club: String
    }

    func call(arguments: Arguments) async throws -> String {
        kit.trend(metric: arguments.metric, club: arguments.club)
    }
}
#endif
