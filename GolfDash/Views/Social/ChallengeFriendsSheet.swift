import SwiftUI
import TrackManKit

/// "Challenge friends" on a finished round's page, once you're on the Feed.
struct ChallengeFriendsButton: View {
    @EnvironmentObject private var social: SocialSession
    @EnvironmentObject private var session: AppSession
    let round: StoredRound
    @State private var showSheet = false

    private var canChallenge: Bool {
        #if DEBUG
        if SampleFeed.isOn { return true }
        #endif
        // Sample rounds are made up, so they don't compete with real friends.
        return !session.isDemo
    }

    var body: some View {
        if social.profile != nil, canChallenge, !FeedAgeStore.isBlocked, round.isFinished,
           ChallengeHoles(holesPlayed: round.holesPlayed, numbers: []) != nil, round.grossScore != nil {
            Button {
                showSheet = true
            } label: {
                Label("Challenge friends to beat it", systemImage: "flag.2.crossed.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.borderedProminent)
            .sheet(isPresented: $showSheet) {
                if let played = ChallengeMatcher.Round(round.facts) {
                    ChallengeFriendsSheet(round: played).themed()
                }
            }
        }
    }
}

/// Picks who to dare and the terms. The defaults are ready, so it's friends,
/// then send.
struct ChallengeFriendsSheet: View {
    @EnvironmentObject private var social: SocialSession
    @EnvironmentObject private var store: ChallengeStore
    @EnvironmentObject private var session: AppSession
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let round: ChallengeMatcher.Round
    /// Nil until loaded.
    @State private var friends: [GolferSummary]?
    @State private var picked: Set<UUID> = []
    @State private var anyCourse: Bool
    @State private var metric: ChallengeMetric
    @State private var days = 14
    @State private var message = ""
    @State private var sending = false
    @State private var errorMessage: String?

    private var hasNet: Bool { round.entry.net != nil }
    private var canUseAnyCourse: Bool { round.entry.netToPar != nil }
    private var course: String? { round.entry.course.flatMap { $0.isEmpty ? nil : $0 } }

    init(round: ChallengeMatcher.Round) {
        self.round = round
        _anyCourse = State(initialValue: (round.entry.course ?? "").isEmpty)
        _metric = State(initialValue: round.entry.net == nil ? .gross : .net)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(course ?? "Course round").font(.headline).foregroundStyle(Theme.ink)
                            Text([round.holes.title, round.entry.tee.map { "\($0) tees" }].compactMap { $0 }.joined(separator: ", "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(round.entry.gross)").font(Theme.score(.largeTitle)).foregroundStyle(Theme.pine)
                    }
                    .accessibilityElement(children: .combine)
                }
                if course == nil && !canUseAnyCourse {
                    Section { Text("This round has no course name, so there's nothing for friends to play.").foregroundStyle(.secondary) }
                } else {
                    friendsSection
                    terms
                }
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Challenge friends")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if sending {
                        ProgressView()
                    } else {
                        Button("Send") { Task { await send() } }
                            .disabled(picked.isEmpty)
                    }
                }
            }
            .task { await load() }
        }
    }

    private var friendsSection: some View {
        Section {
            if let friends {
                if friends.isEmpty {
                    Text("Nobody follows you yet. You can challenge people who do.").foregroundStyle(.secondary)
                    NavigationLink("Find friends") { FindGolfersView() }
                }
                ForEach(friends) { friend in
                    Button {
                        if picked.remove(friend.id) == nil { picked.insert(friend.id) }
                    } label: {
                        HStack {
                            Avatar(name: friend.displayName, seed: friend.username, size: 30)
                            Text(friend.displayName).foregroundStyle(Theme.ink)
                            Spacer()
                            Image(systemName: picked.contains(friend.id) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(picked.contains(friend.id) ? Theme.pine : .secondary)
                        }
                    }
                    .accessibilityAddTraits(picked.contains(friend.id) ? .isSelected : [])
                }
            } else if errorMessage == nil {
                ProgressView().frame(maxWidth: .infinity)
            }
        } header: {
            Text("Friends")
        }
    }

    private var terms: some View {
        Section {
            if course != nil && canUseAnyCourse {
                Picker("Where", selection: $anyCourse) {
                    Text("This course").tag(false)
                    Text("Any course").tag(true)
                }
                .pickerStyle(.segmented)
            }
            if hasNet && !anyCourse {
                Picker("Scoring", selection: $metric) {
                    Text("Net").tag(ChallengeMetric.net)
                    Text("Gross").tag(ChallengeMetric.gross)
                }
                .pickerStyle(.segmented)
            }
            Picker("Time to beat it", selection: $days) {
                ForEach([7, 14, 30], id: \.self) { Text("\($0) days").tag($0) }
            }
            TextField("Add a line, like “Loser buys breakfast”", text: $message, axis: .vertical)
                .lineLimit(1...3)
                .onChange(of: message) { _, text in if text.count > 140 { message = String(text.prefix(140)) } }
        } header: {
            Text("Terms")
        } footer: {
            Text(explanation)
        }
    }

    private var usesNet: Bool { anyCourse || metric == .net }

    private var explanation: String {
        let rule = anyCourse
            ? "Any \(round.holes.count) holes count, scored net against par. Friends need a handicap."
            : usesNet ? "Lowest net score over the same holes wins. It turns to gross if a friend has no handicap."
                : "Fewest strokes over the same holes wins."
        return rule + (usesNet
            ? " The friends you pick see this round's scores, with your net score and course handicap."
            : " The friends you pick see this round's scores.")
    }

    private func load() async {
        do {
            friends = try await social.followers()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func send() async {
        sending = true
        defer { sending = false }
        errorMessage = nil
        var entry = round.entry
        if !usesNet {
            // Scored gross, so the handicap has no reason to leave the phone.
            entry.net = nil
            entry.courseHandicap = nil
        }
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await social.send(.init(players: Array(picked), entry: entry, course: anyCourse ? nil : course, holes: round.holes,
                                        metric: usesNet ? .net : .gross, message: text.isEmpty ? nil : text, days: days))
            await store.refresh(social: social, context: context, isDemo: session.isDemo)
            dismiss()
            ChallengeNotifier.shared.askPermission()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
