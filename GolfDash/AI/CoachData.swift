import Foundation
import SwiftData
import TrackManKit
#if canImport(FoundationModels)
import FoundationModels
#endif

/// The golfer's saved rounds and practice, read off the main thread the first
/// time the coach looks something up, and the list of what it looked up.
/// Reads only.
actor CoachData {
    /// What a lookup covered, as the line under an answer names it.
    enum Topic: String {
        case rounds = "your rounds"
        case holes = "hole-by-hole scores"
        case strokesGained = "strokes gained"
        case practice = "your practice"
    }

    private let container: ModelContainer
    private var rounds: CoachLookups?
    private var practice: CoachLookups?
    private(set) var lookedUp: [String] = []

    init(container: ModelContainer) { self.container = container }

    /// Forgets what the last question looked up.
    func startQuestion() { lookedUp = [] }

    /// Runs one lookup and returns its text.
    func look(up topic: Topic, _ lookup: @Sendable (CoachLookups) -> String) -> String {
        if !lookedUp.contains(topic.rawValue) { lookedUp.append(topic.rawValue) }
        let data = topic == .practice ? practiceLookups() : roundLookups()
        guard let data else { return "The saved data couldn't be read." }
        return lookup(data)
    }

    /// "Looked up: your rounds, strokes gained", or nil when nothing was.
    static func note(for lookedUp: [String]) -> String? {
        lookedUp.isEmpty ? nil : "Looked up: " + lookedUp.joined(separator: ", ")
    }

    private func roundLookups() -> CoachLookups? {
        if let rounds { return rounds }
        guard let saved = try? ModelContext(container).fetch(FetchDescriptor<StoredRound>()) else { return nil }
        rounds = CoachLookups(rounds: saved.filter(\.isFinished).map(\.facts))
        return rounds
    }

    /// Shots of TrackMan's copies of rounds are deleted when sessions are
    /// sorted, so what's saved is practice.
    private func practiceLookups() -> CoachLookups? {
        if let practice { return practice }
        guard let saved = try? ModelContext(container).fetch(FetchDescriptor<StoredShot>()) else { return nil }
        practice = CoachLookups(practice: saved.map(\.record))
        return practice
    }
}

#if canImport(FoundationModels)
@available(iOS 26, *)
extension CoachData {
    /// The lookups as tools for a model session.
    nonisolated var tools: [any Tool] {
        [FindRoundsTool(data: self), RoundHolesTool(data: self), StrokesGainedTool(data: self), PracticeTool(data: self)]
    }
}

@available(iOS 26, *)
struct FindRoundsTool: Tool {
    let data: CoachData
    let name = "findRounds"
    let description = "The golfer's rounds by course and date, newest first: scores, putts, greens, fairways, and their averages."

    @Generable
    struct Arguments {
        @Guide(description: "Part of the course's name, or empty for every course")
        var course: String
        @Guide(description: "First day, like 2026-11-20, or empty")
        var from: String
        @Guide(description: "Last day, like 2026-11-20, or empty")
        var to: String
        @Guide(description: "How many of the newest rounds to use, or 0 for all")
        var count: Int
    }

    func call(arguments: Arguments) async throws -> String {
        await data.look(up: .rounds) {
            $0.findRounds(course: arguments.course, from: arguments.from, to: arguments.to, count: arguments.count)
        }
    }
}

@available(iOS 26, *)
struct RoundHolesTool: Tool {
    let data: CoachData
    let name = "roundHoles"
    let description = "One round hole by hole: par, score, putts and length, with its strokes gained."

    @Generable
    struct Arguments {
        @Guide(description: "The day of the round, like 2026-11-20")
        var date: String
        @Guide(description: "Part of the course's name, or empty")
        var course: String
    }

    func call(arguments: Arguments) async throws -> String {
        await data.look(up: .holes) { $0.holes(date: arguments.date, course: arguments.course) }
    }
}

@available(iOS 26, *)
struct StrokesGainedTool: Tool {
    let data: CoachData
    let name = "strokesGained"
    let description = "Where the golfer gains and loses strokes over recent rounds, by part of the game and starting distance."

    @Generable
    struct Arguments {
        @Guide(description: "One part of the game for all its distances, or all", .anyOf(["all"] + StrokeCategory.allCases.map(\.rawValue)))
        var part: String
        @Guide(description: "Part of the course's name, or empty for every course")
        var course: String
        @Guide(description: "How many of the newest rounds to use, or 0 for all")
        var count: Int
    }

    func call(arguments: Arguments) async throws -> String {
        await data.look(up: .strokesGained) {
            $0.strokesGained(part: arguments.part, course: arguments.course, count: arguments.count)
        }
    }
}

@available(iOS 26, *)
struct PracticeTool: Tool {
    let data: CoachData
    let name = "practiceShots"
    let description = "Practice numbers for a club: averages and spread, or one metric and how it changed by session."

    @Generable
    struct Arguments {
        @Guide(description: "Club, like 7Iron or Driver, or all")
        var club: String
        @Guide(description: "One metric, or all for the main ones", .anyOf(["all"] + ShotToolkit.metricIDs))
        var metric: String
        @Guide(description: "First day, like 2026-11-20, or empty")
        var from: String
        @Guide(description: "Last day, like 2026-11-20, or empty")
        var to: String
    }

    func call(arguments: Arguments) async throws -> String {
        await data.look(up: .practice) {
            $0.practice(club: arguments.club, metric: arguments.metric, from: arguments.from, to: arguments.to)
        }
    }
}
#endif
