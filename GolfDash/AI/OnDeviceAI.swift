import Foundation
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
    struct Answer {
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

    static let coachInstructions = """
    You are a golf coach reading TrackMan launch monitor data for one golfer. \
    Use only the numbers you are given or that your tools return. Never invent a number. \
    Sign conventions for a right-handed golfer: positive club path is in-to-out, negative is out-to-in; \
    positive face angle, face to path and spin axis mean open, right or fade/slice; negative means closed, left or draw/hook. \
    Strike toe/heel: positive is toward the toe. Speak to the golfer as "you", plainly and briefly, without hype.
    """

    static func writeup(for report: DeepDiveReport) async throws -> Writeup {
        #if canImport(FoundationModels)
        if #available(iOS 26, *), isAvailable {
            let session = LanguageModelSession(instructions: coachInstructions)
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

    static func answer(_ question: String, shots: [ShotRecord], club: String?) async throws -> Answer {
        #if canImport(FoundationModels)
        if #available(iOS 26, *), isAvailable {
            let kit = ShotToolkit(shots: shots)
            let focus = club.map { "The golfer picked \(ClubMetrics.label($0)) (club id \($0)); use it unless the question names another club." } ?? ""
            let session = LanguageModelSession(
                tools: [StatsTool(kit: kit), RelationshipTool(kit: kit), TrendTool(kit: kit)],
                instructions: """
                \(coachInstructions)
                You answer questions about these shots: \(kit.overview)
                \(focus)
                Call the tools to get numbers before answering. Use metric ids and club ids exactly as listed, or "all" for every club.
                Ask for at most two charts that show the evidence for your answer.
                """
            )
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

    private static var statusMessage: String {
        if case .unavailable(let reason) = status { return reason }
        return "Apple Intelligence isn't available right now."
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
