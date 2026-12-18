import SwiftData
import SwiftUI
import TrackManKit

/// Two lines at the top of a round: where the strokes went and how the round
/// compares with the player's usual. Code finds the insight and its numbers,
/// so it shows at once on any iPhone; with Apple Intelligence the lines are
/// then reworded on the phone, keeping the same numbers.
struct RoundSummaryCard: View {
    let round: StoredRound
    @Environment(\.modelContext) private var modelContext
    @AppStorage(StrokesBaselineLevel.storageKey) private var baseline: StrokesBaselineLevel = .tour
    @State private var insight: RoundInsight?
    @State private var reworded = false

    /// Rewordings already written this launch, so going back and forth
    /// between rounds doesn't ask the model again.
    @MainActor private static var cache: [String: RoundInsight] = [:]

    private var cacheKey: String { "\(round.id)|\(baseline.rawValue)" }

    var body: some View {
        Group {
            if let insight {
                VStack(alignment: .leading, spacing: 6) {
                    Label(reworded ? "Round summary · Apple Intelligence" : "Round summary", systemImage: "sparkles")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.pine)
                    Text(insight.headline)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if !insight.detail.isEmpty {
                        Text(insight.detail)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
                .accessibilityElement(children: .combine)
                .animation(.default, value: insight)
            }
        }
        .task(id: cacheKey) { await load() }
    }

    private func load() async {
        if let cached = Self.cache[cacheKey] {
            insight = cached
            reworded = true
            return
        }
        reworded = false
        guard let written = RoundInsights.make(round.facts, baseline: recentRounds(), against: baseline) else {
            insight = nil
            return
        }
        insight = written
        let key = cacheKey
        if let better = await OnDeviceAI.roundSummary(written), !Task.isCancelled {
            Self.cache[key] = better
            insight = better
            reworded = true
        }
    }

    /// The rounds before this one, as the coach compares them; recent
    /// rounds when there are too few.
    private func recentRounds() -> [RoundFacts] {
        let all = (try? modelContext.fetch(FetchDescriptor<StoredRound>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
        let others = all.filter { $0.isFinished && $0.id != round.id }
        let before = others.filter { $0.date < round.date }.prefix(CoachContext.baselineRounds)
        let rounds = before.count >= 3 ? Array(before) : Array(others.prefix(CoachContext.baselineRounds))
        return rounds.map(\.facts)
    }
}
