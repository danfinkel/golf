import SwiftUI
import TrackManKit

/// Opens one challenge. A type of its own, because the feed already uses
/// plain ids for posts.
struct ChallengeRoute: Hashable, Identifiable {
    let id: UUID
}

// MARK: - Words

extension Challenge {
    /// "Pine Hollow GC, front 9", or "Any course, 18 holes".
    var placeLabel: String { "\(course ?? "Any course"), \(holes.title.lowercased())" }

    /// "9 days left", "Last day", "Time's up".
    var timeLabel: String {
        let left = endsAt.timeIntervalSinceNow
        if left <= 0 { return "Time's up" }
        let days = Int((left / 86_400).rounded(.up))
        return days <= 1 ? "Last day" : "\(days) days left"
    }

    /// "Beat Sam's 43", however the challenge is scored.
    func title(for me: UUID) -> String {
        guard let target, let entry = target.entry else { return "Challenge" }
        let score = course == nil ? "\(scoreLabel(entry) ?? "\(entry.gross)") net" : "\(entry.gross)"
        return targetID == me ? "Beat your \(score)" : "Beat \(target.firstName)'s \(score)"
    }
}

extension ChallengePlayer {
    /// Said of a round so nobody has to wonder about it.
    var entryNote: String? {
        var notes: [String] = []
        if entry?.source == .typed { notes.append("Typed in") }
        if removedCount == 1 { notes.append("Took out 1 round") }
        if removedCount > 1 { notes.append("Took out \(removedCount) rounds") }
        return notes.isEmpty ? nil : notes.joined(separator: " · ")
    }
}

// MARK: - Shared pieces

/// A white card like the rest of the feed's.
private struct ChallengeCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: Theme.ink.opacity(0.08), radius: 6, y: 2)
    }
}

/// The deep green card a target or a dare sits on.
private struct TargetCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .foregroundStyle(.white)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.roundHeader, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// The yellow button for the thing to do next.
private struct FlagButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color(red: 0.10, green: 0.16, blue: 0.12))
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Theme.flag.opacity(configuration.isPressed || !isEnabled ? 0.6 : 1), in: Capsule())
            .contentShape(Capsule())
    }
}

/// Places, names and scores. A friend's score stays hidden until you've
/// watched how it went.
private struct StandingsRows: View {
    let challenge: Challenge
    let me: UUID
    let hidden: Set<UUID>

    var body: some View {
        // Places would give the hidden scores away.
        let showsPlaces = hidden.isEmpty
        VStack(spacing: 8) {
            ForEach(challenge.standings) { standing in
                let player = standing.player
                HStack(spacing: 10) {
                    Text(showsPlaces ? standing.place ?? "–" : "–")
                        .font(Theme.score(.headline))
                        .foregroundStyle(standing.place == "1" && showsPlaces ? Theme.pine : .secondary)
                        .frame(width: 26)
                    Avatar(name: player.displayName, seed: player.username, size: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(player.id == me ? "You" : player.displayName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                        if let note = player.entryNote {
                            Text(note).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 8)
                    score(player)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder private func score(_ player: ChallengePlayer) -> some View {
        if hidden.contains(player.id) {
            Text("Played").font(.footnote.weight(.semibold)).foregroundStyle(Theme.pine)
        } else if let entry = player.entry, let score = challenge.scoreLabel(entry) {
            VStack(alignment: .trailing, spacing: 0) {
                Text(score).font(Theme.score(.title3)).foregroundStyle(Theme.ink)
                if challenge.metric == .net {
                    Text("shot \(entry.gross)").font(.caption2).foregroundStyle(.secondary)
                }
            }
        } else {
            Text(waiting(player)).font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func waiting(_ player: ChallengePlayer) -> String {
        switch player.status {
        case .declined: return "Can't play"
        case .invited: return challenge.endsAt > .now ? "Hasn't answered" : "Didn't answer"
        case .accepted: return challenge.isOver() ? "Didn't play" : "Still to play"
        }
    }
}

// MARK: - A dare to answer

struct ChallengeInviteCard: View {
    @EnvironmentObject private var social: SocialSession
    @EnvironmentObject private var store: ChallengeStore
    @EnvironmentObject private var session: AppSession
    @Environment(\.modelContext) private var context
    let challenge: Challenge
    /// Called once it's accepted, to open it.
    let onAccept: (UUID) -> Void
    @State private var busy = false
    @State private var errorMessage: String?
    @State private var reporting = false

    var body: some View {
        if let target = challenge.target, let entry = target.entry {
            TargetCard {
                HStack(spacing: 10) {
                    Avatar(name: target.displayName, seed: target.username, size: 38)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(target.displayName) dares you to beat \(challenge.course == nil ? "\(challenge.scoreLabel(entry) ?? "") net" : "\(entry.gross)")")
                            .font(.headline)
                        Text("\(challenge.placeLabel) · \(challenge.timeLabel)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }
                .accessibilityElement(children: .combine)
                if let message = challenge.message {
                    Text("“\(message)”").font(.body)
                }
                Button("Accept") { answer(true) }
                    .buttonStyle(FlagButtonStyle())
                    .disabled(busy)
                Text(challenge.metric == .net && store.hasNet
                     ? "Your first round there counts. The players see its score, with your net score and course handicap."
                     : "Your first round there counts. The players see its score.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.8))
                if let errorMessage {
                    Text(errorMessage).font(.footnote.weight(.semibold)).foregroundStyle(Theme.flag)
                }
                HStack {
                    Button("Not this time") { answer(false) }
                        .disabled(busy)
                    Spacer()
                    Button("Report") { reporting = true }
                }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderless)
                .tint(.white)
            }
            .sheet(isPresented: $reporting) {
                ReportSheet(target: .golfer(target.id), subject: "this challenge by @\(target.username)").themed()
            }
        }
    }

    private func answer(_ accept: Bool) {
        busy = true
        errorMessage = nil
        Task {
            defer { busy = false }
            do {
                try await social.answer(challenge.id, accept: accept, hasNet: store.hasNet)
                await store.refresh(social: social, context: context, isDemo: session.isDemo)
                if accept {
                    onAccept(challenge.id)
                    ChallengeNotifier.shared.askPermission()
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - The Compete list

/// The feed's Compete section: dares, challenges going on, rivalries and
/// past ones. Rows for the feed's List.
struct ChallengeRows: View {
    @EnvironmentObject private var store: ChallengeStore
    let me: UUID
    let open: (UUID) -> Void

    var body: some View {
        let invitations = store.invitations(for: me)
        // A result to watch comes first, wherever its challenge stands.
        let results = (store.active(for: me) + store.finished(for: me)).filter { !store.unwatched($0, me: me).isEmpty }
        let active = store.active(for: me).filter { store.unwatched($0, me: me).isEmpty }
        let finished = store.finished(for: me).filter { store.unwatched($0, me: me).isEmpty }
        // Results you haven't watched stay out of the count.
        let rivalries = Rivalry.all(for: me, in: store.challenges.filter { store.unwatched($0, me: me).isEmpty })
        Group {
            if let error = store.loadError {
                Text(error).font(.footnote).foregroundStyle(.red)
            }
            if !store.isLoaded && store.loadError == nil {
                ProgressView().frame(maxWidth: .infinity)
            } else if results.isEmpty && invitations.isEmpty && active.isEmpty && finished.isEmpty && store.loadError == nil {
                ContentUnavailableView {
                    Label("No challenges yet", systemImage: "flag.2.crossed")
                } description: {
                    Text("Open one of your rounds and tap Challenge friends, or tap Take it on under a friend's round.")
                }
            }
            ForEach(results) { row($0) }
            ForEach(invitations) { ChallengeInviteCard(challenge: $0, onAccept: open) }
            ForEach(active) { row($0) }
            if !rivalries.isEmpty {
                header("Rivalries")
                ChallengeCard {
                    ForEach(rivalries) { rivalry in
                        HStack {
                            Avatar(name: rivalry.opponent.displayName, seed: rivalry.opponent.username, size: 30)
                            Text(rivalry.opponent.displayName).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                            Spacer()
                            Text(rivalry.label).font(Theme.score(.subheadline)).foregroundStyle(Theme.ink)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if !finished.isEmpty {
                header("Finished")
                ForEach(finished) { row($0) }
            }
        }
        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    private func header(_ text: String) -> some View {
        Text(text).font(Theme.display(.title3)).foregroundStyle(Theme.ink).padding(.top, 8)
    }

    private func row(_ challenge: Challenge) -> some View {
        ZStack {
            NavigationLink(value: ChallengeRoute(id: challenge.id)) { EmptyView() }.opacity(0)
            ChallengeSummaryCard(challenge: challenge, me: me)
        }
    }
}

/// One challenge in a list: what it is, what's next, and where it stands.
struct ChallengeSummaryCard: View {
    @EnvironmentObject private var store: ChallengeStore
    let challenge: Challenge
    let me: UUID

    var body: some View {
        let hidden = Set(store.unwatched(challenge, me: me).map(\.id))
        ChallengeCard {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(challenge.title(for: me)).font(.headline).foregroundStyle(Theme.ink)
                    Text(challenge.placeLabel).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(challenge.isOver() ? "Finished" : challenge.timeLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            if let next {
                Label(next, systemImage: hidden.isEmpty ? "flag.fill" : "play.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.pine)
            }
            StandingsRows(challenge: challenge, me: me, hidden: hidden)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private var next: String? {
        if let opponent = store.unwatched(challenge, me: me).first { return "\(opponent.firstName) against you: see how it went" }
        if store.questions[challenge.id] != nil { return "Is this the round?" }
        guard store.isYourTurn(challenge, me: me), let goal = store.goal(challenge) else { return nil }
        return goalText(challenge, goal)
    }
}

/// "Shoot 39 or better to win", or net when there's no handicap to go by.
private func goalText(_ challenge: Challenge, _ goal: Challenge.Goal) -> String {
    if challenge.course == nil { return "Net \(RoundMetrics.toParLabel(goal.winning)) or better wins" }
    return challenge.metric == .net && goal.strokes == nil
        ? "Net \(goal.winning) or better wins"
        : "Shoot \(goal.winning) or better to win"
}

/// Home's card for the challenge that most needs you; nothing when none does.
struct HomeChallengeCard: View {
    @EnvironmentObject private var social: SocialSession
    @EnvironmentObject private var store: ChallengeStore

    var body: some View {
        if let me = social.profile?.id, !FeedAgeStore.isBlocked, let challenge = pick(me) {
            NavigationLink(value: ChallengeRoute(id: challenge.id)) {
                ChallengeSummaryCard(challenge: challenge, me: me)
            }
            .buttonStyle(.plain)
        }
    }

    /// A result to watch, then a round to settle, then a round to play.
    private func pick(_ me: UUID) -> Challenge? {
        let active = store.active(for: me)
        return (active + store.finished(for: me)).first { !store.unwatched($0, me: me).isEmpty }
            ?? active.first { store.questions[$0.id] != nil }
            ?? active.first { store.isYourTurn($0, me: me) }
    }
}

// MARK: - One challenge

struct ChallengeDetailView: View {
    @EnvironmentObject private var social: SocialSession
    @EnvironmentObject private var store: ChallengeStore
    @EnvironmentObject private var session: AppSession
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var watching: ChallengePlayer?
    @State private var chased: ChallengeRoute?
    @State private var busy = false
    @State private var errorMessage: String?
    @State private var confirming: Confirmation?
    @State private var reporting = false

    private enum Confirmation: Identifiable {
        case remove, leave
        var id: Self { self }
    }

    var body: some View {
        Group {
            if let me = social.profile?.id, let challenge = store.challenge(id) {
                page(challenge, me: me)
            } else if social.profile == nil || !store.isLoaded {
                // Opened from a notification, before the challenges are here.
                if let error = store.loadError { Text(error).font(.footnote).foregroundStyle(.secondary).padding() } else { ProgressView() }
            } else {
                ContentUnavailableView("This challenge is over", systemImage: "flag.slash",
                                       description: Text("It was called off, or you've left it."))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.ground.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $chased) { ChallengeDetailView(id: $0.id) }
    }

    private func page(_ challenge: Challenge, me: UUID) -> some View {
        let unwatched = store.unwatched(challenge, me: me)
        return ScrollView {
            VStack(spacing: 14) {
                ForEach(unwatched) { opponent in
                    TargetCard {
                        Text(challenge.targetID == me ? "\(opponent.firstName) took on your round" : "Your round is in")
                            .font(Theme.display(.title2))
                        Button {
                            watching = opponent
                        } label: {
                            Label("See how it went", systemImage: "play.fill")
                        }
                        .buttonStyle(FlagButtonStyle())
                    }
                }
                if challenge.player(me)?.status == .invited {
                    ChallengeInviteCard(challenge: challenge, onAccept: { _ in })
                }
                if let question = store.questions[id] { questionCard(question, challenge) }
                if store.isYourTurn(challenge, me: me) { goalCards(challenge) }
                ChallengeCard {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(challenge.placeLabel).font(.headline).foregroundStyle(Theme.ink)
                            Text("\(challenge.isOver() ? "Finished" : challenge.timeLabel) · \(scoring(challenge))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    StandingsRows(challenge: challenge, me: me, hidden: Set(unwatched.map(\.id)))
                    if let tees = teesNote(challenge) {
                        Text(tees).font(.caption).foregroundStyle(.secondary)
                    }
                    if let message = challenge.message {
                        Text("“\(message)”").font(.subheadline).foregroundStyle(Theme.ink)
                    }
                }
                ForEach(rematches(challenge, me: me, unwatched: unwatched)) { opponent in
                    Button("Your turn: beat \(opponent.firstName)'s \(opponent.entry?.gross ?? 0)") { chase(opponent) }
                        .buttonStyle(FlagButtonStyle())
                        .disabled(busy)
                }
                ForEach(watchable(challenge, me: me, unwatched: unwatched)) { opponent in
                    Button("Replay you against \(opponent.firstName)") { watching = opponent }
                        .font(.subheadline.weight(.semibold))
                }
                if let errorMessage {
                    Text(errorMessage).font(.footnote).foregroundStyle(.red)
                }
            }
            .padding()
        }
        .navigationTitle(challenge.title(for: me))
        .refreshable { await refresh() }
        .toolbar { menu(challenge, me: me) }
        .sheet(item: $watching) { opponent in
            ChallengeReplayView(challenge: challenge, me: me, opponent: opponent)
                .themed()
        }
        .sheet(isPresented: $reporting) {
            if let creator = challenge.player(challenge.creatorID) {
                ReportSheet(target: .golfer(creator.id), subject: "this challenge by @\(creator.username)").themed()
            }
        }
        .confirmationDialog(confirming == .remove ? "Take your round out?" : leaveTitle(challenge, me: me),
                            isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
                            titleVisibility: .visible, presenting: confirming) { choice in
            switch choice {
            case .remove: Button("Take it out", role: .destructive) { act { try await social.removeRound(from: id) } }
            case .leave: Button(leaveTitle(challenge, me: me), role: .destructive) {
                act {
                    try await social.leave(id)
                    dismiss()
                }
            }
            }
        } message: { choice in
            if choice == .remove { Text("Your next round there counts instead. The others can see you took one out.") }
        }
    }

    private func scoring(_ challenge: Challenge) -> String {
        if challenge.course == nil { return "Net score against par" }
        return challenge.metric == .net ? "Net score" : "Strokes, no handicaps"
    }

    private func teesNote(_ challenge: Challenge) -> String? {
        let tees = Set(challenge.players.compactMap { $0.entry?.tee })
        guard challenge.course != nil, tees.count > 1 else { return nil }
        return "Played from different tees: \(tees.sorted().joined(separator: ", "))."
    }

    // MARK: The number to beat

    @ViewBuilder private func goalCards(_ challenge: Challenge) -> some View {
        if let goal = store.goal(challenge) {
            let toPar = challenge.course == nil
            let net = toPar || (challenge.metric == .net && goal.strokes == nil)
            TargetCard {
                VStack(spacing: 4) {
                    Text(net ? "This net score or better wins" : "Shoot this or better to win")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.85))
                    Text(toPar ? RoundMetrics.toParLabel(goal.winning) : "\(goal.winning)")
                        .font(.system(size: 84, weight: .heavy, design: Theme.design))
                        .minimumScaleFactor(0.6)
                    Text(goalDetail(challenge, goal, toPar: toPar))
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.85))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
        if let problem = store.problems[id] {
            ChallengeCard {
                Label("Your round didn't go in", systemImage: "exclamationmark.triangle").font(.headline).foregroundStyle(Theme.ink)
                Text(problem).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        ChallengeCard {
            detail("Course", challenge.course ?? "Any")
            detail("Holes", challenge.holes.title)
            detail("Time left", challenge.timeLabel)
            Text("Your first finished round there counts. It goes in by itself once it's in D-Plane.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        if let target = challenge.target, !challenge.slips.isEmpty {
            ChallengeCard {
                Text("Where \(target.firstName) slipped").font(.headline).foregroundStyle(Theme.ink)
                ForEach(challenge.slips, id: \.number) { hole in
                    detail("Hole \(hole.number), par \(hole.par ?? 0)", "\(hole.score ?? 0)")
                }
            }
        }
    }

    private func goalDetail(_ challenge: Challenge, _ goal: Challenge.Goal, toPar: Bool) -> String {
        let tie = "\(toPar ? RoundMetrics.toParLabel(goal.halving) : "\(goal.halving)") ties."
        guard let mine = goal.strokes else { return tie }
        let theirs = challenge.target?.entry?.strokes.map { ", \(challenge.target?.firstName ?? "they") gets \($0)" } ?? ""
        // The round itself decides the strokes, from its own course handicap.
        return "\(tie) You usually get \(mine) \(mine == 1 ? "stroke" : "strokes")\(theirs)."
    }

    private func detail(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).fontWeight(.semibold).foregroundStyle(Theme.ink).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    // MARK: Is this the one?

    private func questionCard(_ question: ChallengeStore.Question, _ challenge: Challenge) -> some View {
        let entry = question.round.entry
        return ChallengeCard {
            Text("Is this the one?").font(Theme.display(.title2)).foregroundStyle(Theme.ink)
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.course ?? "Course round").font(.headline).foregroundStyle(Theme.ink)
                    Text("\(question.round.holes.title), \(entry.playedAt.feedLabel)").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(entry.gross)").font(Theme.score(.largeTitle)).foregroundStyle(Theme.pine)
            }
            .accessibilityElement(children: .combine)
            Text(reason(question.doubt, challenge)).font(.subheadline).foregroundStyle(.secondary)
            Button("Yes, count it") { settle(question, counts: true) }
                .buttonStyle(FlagButtonStyle())
            Button("No, not this one") { settle(question, counts: false) }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 36)
        }
        .disabled(busy)
    }

    private func reason(_ doubt: ChallengeMatcher.Doubt, _ challenge: Challenge) -> String {
        switch doubt {
        case .courseName: return "The challenge is at \(challenge.course ?? "another course"). The names don't quite match."
        case .whichNine: return "The challenge is over the \(challenge.holes.title.lowercased()), and one of the rounds doesn't say which nine it was."
        case .sameDay: return "You played it the day you accepted. Only a round started after that counts."
        }
    }

    private func settle(_ question: ChallengeStore.Question, counts: Bool) {
        busy = true
        Task {
            await store.settle(question, counts: counts, social: social, context: context, isDemo: session.isDemo)
            errorMessage = counts ? store.problems[id] : nil
            busy = false
        }
    }

    // MARK: Afterwards

    /// Friends who are ahead of you, whose round you could go after next.
    private func rematches(_ challenge: Challenge, me: UUID, unwatched: [ChallengePlayer]) -> [ChallengePlayer] {
        guard unwatched.isEmpty else { return [] }
        return challenge.players.filter { player in
            if case .lost = challenge.outcome(for: me, against: player.id) { return player.id != me }
            return false
        }
    }

    private func watchable(_ challenge: Challenge, me: UUID, unwatched: [ChallengePlayer]) -> [ChallengePlayer] {
        challenge.players.filter { player in
            player.id != me && !unwatched.contains { $0.id == player.id }
                && ChallengeReplay(challenge, me: me, opponent: player.id) != nil
        }
    }

    private func chase(_ opponent: ChallengePlayer) {
        act {
            let made = try await social.chase(opponent.id, in: id)
            await refresh()
            chased = ChallengeRoute(id: made)
            ChallengeNotifier.shared.askPermission()
        }
    }

    // MARK: Leaving

    private func leaveTitle(_ challenge: Challenge, me: UUID) -> String {
        challenge.targetID == me ? "Call it off for everyone" : "Leave this challenge"
    }

    @ToolbarContentBuilder private func menu(_ challenge: Challenge, me: UUID) -> some ToolbarContent {
        let mine = challenge.player(me)
        let isTarget = challenge.targetID == me
        let anyPlayed = challenge.players.contains { $0.id != challenge.targetID && $0.entry != nil }
        let canLeave = isTarget ? !anyPlayed : mine?.entry == nil && mine?.status == .accepted
        let canRemove = !isTarget && mine?.entry != nil && challenge.endsAt > .now
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if canRemove { Button("Wrong round", systemImage: "arrow.uturn.backward") { confirming = .remove } }
                if canLeave { Button(leaveTitle(challenge, me: me), systemImage: "xmark", role: .destructive) { confirming = .leave } }
                if challenge.creatorID != me { Button("Report", systemImage: "exclamationmark.bubble") { reporting = true } }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("Challenge options")
            .disabled(!canRemove && !canLeave && challenge.creatorID == me)
        }
    }

    // MARK: Calls

    private func refresh() async {
        await store.refresh(social: social, context: context, isDemo: session.isDemo)
    }

    private func act(_ work: @escaping () async throws -> Void) {
        busy = true
        errorMessage = nil
        Task {
            defer { busy = false }
            do {
                try await work()
                await refresh()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
