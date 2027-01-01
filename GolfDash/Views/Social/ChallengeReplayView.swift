import SwiftUI
import TrackManKit

/// Two finished rounds told like a live match: one hole at a time, slowing
/// down for the last two. Without hole scores it goes straight to the result.
struct ChallengeReplayView: View {
    @EnvironmentObject private var store: ChallengeStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let challenge: Challenge
    let me: UUID
    let opponent: ChallengePlayer
    /// Holes shown so far.
    @State private var played = 0
    @State private var playing: Task<Void, Never>?

    private let replay: ChallengeReplay?

    init(challenge: Challenge, me: UUID, opponent: ChallengePlayer) {
        self.challenge = challenge
        self.me = me
        self.opponent = opponent
        replay = ChallengeReplay(challenge, me: me, opponent: opponent.id)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("\(challenge.placeLabel)\(challenge.metric == .net ? ", net" : "")")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if let replay {
                        match(replay)
                    } else {
                        result
                    }
                }
                .padding()
            }
            .background(Theme.ground.ignoresSafeArea())
            .navigationTitle("You and \(opponent.firstName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .onAppear { if replay == nil { store.markWatched(challenge.id, opponent.id) } }
        .onDisappear { playing?.cancel() }
    }

    // MARK: Hole by hole

    @ViewBuilder private func match(_ replay: ChallengeReplay) -> some View {
        let shown = Array(replay.holes.prefix(played))
        let isOver = played == replay.holes.count
        Text(replay.headline(after: played, opponent: opponent.firstName))
            .font(Theme.display(.title))
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 72, alignment: .topLeading)
            .contentTransition(.opacity)
            .accessibilityIdentifier("replayHeadline")
        VStack(spacing: 10) {
            side("You", player: challenge.player(me), score: shown.isEmpty ? nil : shown.map(\.mine).reduce(0, +))
            LeadChart(holes: replay.holes, played: played)
            side(opponent.displayName, player: opponent, score: shown.isEmpty ? nil : shown.map(\.theirs).reduce(0, +))
            Text("Bars show who leads after each hole.").font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        VStack(spacing: 10) {
            ForEach(Array(stride(from: 0, to: replay.holes.count, by: 9)), id: \.self) { start in
                ScoreGrid(holes: Array(replay.holes[start..<min(start + 9, replay.holes.count)]), shown: played - start, opponent: opponent.firstName)
            }
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        Button {
            if playing != nil { finish(replay) } else { play(replay) }
        } label: {
            Text(playing != nil ? "Skip to the end" : isOver ? "Play it again" : "Play the match")
                .frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.borderedProminent)
        .sensoryFeedback(trigger: played) { _, now in
            guard now > 0 else { return nil }
            guard now == replay.holes.count else { return .impact(weight: .light) }
            return (replay.holes.last?.lead ?? 0) >= 0 ? .success : .warning
        }
    }

    private func side(_ name: String, player: ChallengePlayer?, score: Int?) -> some View {
        HStack(spacing: 10) {
            Avatar(name: player?.displayName ?? name, seed: player?.username, size: 34)
            Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
            Spacer()
            Text(score.map { "\($0)" } ?? "–").font(Theme.score(.title)).foregroundStyle(Theme.ink)
        }
        .accessibilityElement(children: .combine)
    }

    private func play(_ replay: ChallengeReplay) {
        guard !reduceMotion else { return finish(replay) }
        played = 0
        let count = replay.holes.count
        playing = Task { @MainActor in
            while played < count {
                // Eighteen go a little faster, and the finish is slow either way.
                let wait = played >= count - 2 ? 1_500 : count > 9 ? 550 : 850
                try? await Task.sleep(for: .milliseconds(wait))
                guard !Task.isCancelled else { return }
                withAnimation(.snappy) { played += 1 }
            }
            playing = nil
            store.markWatched(challenge.id, opponent.id)
        }
    }

    private func finish(_ replay: ChallengeReplay) {
        playing?.cancel()
        playing = nil
        withAnimation(reduceMotion ? nil : .snappy) { played = replay.holes.count }
        store.markWatched(challenge.id, opponent.id)
    }

    // MARK: Only the score

    private var result: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(resultHeadline)
                .font(Theme.display(.title))
                .foregroundStyle(Theme.ink)
                .accessibilityIdentifier("replayHeadline")
            VStack(spacing: 10) {
                finalScore("You", player: challenge.player(me))
                finalScore(opponent.displayName, player: opponent)
            }
            .padding(14)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            if challenge.course != nil {
                Text("There's no replay, because one of the rounds has no hole scores.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func finalScore(_ name: String, player: ChallengePlayer?) -> some View {
        HStack(spacing: 10) {
            Avatar(name: player?.displayName ?? name, seed: player?.username, size: 34)
            Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
            Spacer()
            Text(player?.entry.flatMap(challenge.scoreLabel) ?? "–").font(Theme.score(.title)).foregroundStyle(Theme.ink)
        }
        .accessibilityElement(children: .combine)
    }

    private var resultHeadline: String {
        switch challenge.outcome(for: me, against: opponent.id) {
        case .won(let by): return "You beat \(opponent.firstName) by \(by)"
        case .lost(let by): return "\(opponent.firstName) wins by \(by)"
        case .halved: return "Halved. Nothing in it"
        case nil: return "Still to play"
        }
    }
}

/// A bar per hole, up when you're ahead and down when you're behind.
private struct LeadChart: View {
    let holes: [ChallengeReplay.Hole]
    let played: Int

    private let half: CGFloat = 52

    var body: some View {
        // At least three strokes tall, so a one-stroke lead doesn't fill it.
        let most = CGFloat(max(holes.map { abs($0.lead) }.max() ?? 0, 3))
        HStack(spacing: 3) {
            ForEach(Array(holes.enumerated()), id: \.offset) { index, hole in
                let height = index < played ? half * CGFloat(abs(hole.lead)) / most : 0
                VStack(spacing: 0) {
                    bar(hole.lead > 0 ? height : 0, color: Theme.pine).frame(height: half, alignment: .bottom)
                    Rectangle().fill(index < played && hole.lead == 0 ? Theme.fairway : Theme.ink.opacity(0.2)).frame(height: 2)
                    bar(hole.lead < 0 ? height : 0, color: Theme.flag).frame(height: half, alignment: .top)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    private func bar(_ height: CGFloat, color: Color) -> some View {
        RoundedRectangle(cornerRadius: 3).fill(color).frame(height: height)
    }
}

/// Hole numbers over both scores, the better one on each hole filled in.
private struct ScoreGrid: View {
    let holes: [ChallengeReplay.Hole]
    let shown: Int
    let opponent: String

    var body: some View {
        Grid(horizontalSpacing: 3, verticalSpacing: 4) {
            GridRow {
                label("")
                ForEach(holes) { Text("\($0.number)").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity) }
            }
            GridRow {
                label("You")
                ForEach(Array(holes.enumerated()), id: \.offset) { cell($0.element.mine, against: $0.element.theirs, shows: $0.offset < shown) }
            }
            GridRow {
                label(opponent)
                ForEach(Array(holes.enumerated()), id: \.offset) { cell($0.element.theirs, against: $0.element.mine, shows: $0.offset < shown) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(holes.prefix(max(shown, 0)).map { "Hole \($0.number): you \($0.mine), \(opponent) \($0.theirs)" }.joined(separator: ". "))
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7).frame(width: 34, alignment: .leading)
    }

    private func cell(_ score: Int, against other: Int, shows: Bool) -> some View {
        Text(shows ? "\(score)" : " ")
            .font(.footnote.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(score < other ? Theme.card : Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 24)
            .background(shows && score < other ? Theme.pine : Theme.ground, in: RoundedRectangle(cornerRadius: 6))
    }
}
