import SwiftData
import SwiftUI
import TrackManKit

/// The feed's leaderboard: your best round of the past 7 days against those
/// of golfers you follow, by gross or net score. Rows for the feed's List.
///
/// Friends' rounds come from their posts. Yours come from this phone, so
/// you're on your own board even when you haven't shared the round.
struct LeaderboardRows: View {
    @EnvironmentObject private var session: AppSession
    @Query(sort: \StoredRound.date) private var storedRounds: [StoredRound]
    @AppStorage("leaderboardMetric") private var metric: LeaderboardMetric = .gross
    /// Nine or eighteen; nil until picked, to open on the one most golfers played.
    @State private var pickedHoles: Int?
    let profile: SocialProfile
    /// Friends' posts from the past week; nil until loaded.
    let week: [FeedItem]?
    let loadError: String?

    var body: some View {
        let rounds = entries
        let holes = pickedHoles ?? WeeklyLeaderboard.usualHoles(rounds)
        let standings = WeeklyLeaderboard.standings(rounds, holes: holes, metric: metric)
        let unranked = metric == .net ? WeeklyLeaderboard.withoutNet(rounds, holes: holes) : []
        Group {
            controls(holes: holes)
            if let loadError {
                Text(loadError).font(.footnote).foregroundStyle(.red)
            }
            if week == nil && loadError == nil {
                ProgressView().frame(maxWidth: .infinity)
            } else {
                ForEach(standings) { standing in
                    row(standing.round, place: standing.place, isLeader: standing.rank == 1)
                }
                ForEach(unranked, id: \.golferID) { round in
                    row(round, place: "–", isLeader: false)
                }
                if standings.isEmpty && unranked.isEmpty {
                    ContentUnavailableView("No \(holes)-hole rounds this week", systemImage: "trophy",
                                           description: Text("Your rounds, and those friends share, show up here for 7 days."))
                } else if loadError == nil && !rounds.contains(where: { $0.golferID != profile.id }) {
                    Text("Friends join the board when they share a round.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if metric == .net {
                    ShareNetToggle()
                        .padding(14)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
        .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    private func controls(holes: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("Holes", selection: Binding(get: { holes }, set: { pickedHoles = $0 })) {
                    ForEach(WeeklyLeaderboard.holeCounts, id: \.self) { Text("\($0) holes").tag($0) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                Spacer()
                Picker("Rank by", selection: $metric) {
                    ForEach(LeaderboardMetric.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 170)
            }
            Text(metric == .gross
                 ? "Best round in the past 7 days, by strokes taken."
                 : "Best round in the past 7 days, after handicap strokes.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Rows

    @ViewBuilder
    private func row(_ round: LeaderboardRound, place: String, isLeader: Bool) -> some View {
        if round.golferID == profile.id {
            if let stored = storedRounds.first(where: { $0.id == round.roundID }) {
                ZStack {
                    NavigationLink { RoundDetailView(round: stored) } label: { EmptyView() }.opacity(0)
                    LeaderboardRow(place: place, isLeader: isLeader, isMe: true, name: "You",
                                   avatarName: profile.displayName, username: profile.username,
                                   course: stored.courseName, note: myNote(stored), round: round, metric: metric)
                }
            }
        } else if let post = week?.first(where: { $0.id.uuidString == round.roundID }) {
            ZStack {
                NavigationLink(value: post.id) { EmptyView() }.opacity(0)
                LeaderboardRow(place: place, isLeader: isLeader, isMe: false, name: post.displayName,
                               avatarName: post.displayName, username: post.username, course: post.roundSummary?.course,
                               note: round.score(metric) == nil ? "Doesn't share a net score" : nil,
                               round: round, metric: metric)
            }
        }
    }

    private func myNote(_ stored: StoredRound) -> String? {
        if metric == .net && stored.netScore == nil { return "This round has no net score" }
        return stored.sharedPostID == nil ? "Not shared, so only you see it" : nil
    }

    // MARK: Rounds

    private var entries: [LeaderboardRound] {
        let friends = (week ?? []).compactMap { post -> LeaderboardRound? in
            guard let summary = post.roundSummary else { return nil }
            return LeaderboardRound(golferID: post.ownerID, roundID: post.id.uuidString, playedAt: post.playedAt,
                                    holes: summary.holesPlayed, gross: summary.gross, net: summary.net, toPar: summary.toPar)
        }
        return friends + (showsMyRounds ? storedRounds.filter(\.isFinished) : []).compactMap { round in
            LeaderboardRound(golferID: profile.id, roundID: round.id, playedAt: round.date,
                             holes: round.holesPlayed, gross: round.grossScore, net: round.netScore, toPar: round.toPar)
        }
    }

    /// Sample rounds are made up, so they don't compete with real friends.
    private var showsMyRounds: Bool {
        #if DEBUG
        if SampleFeed.isOn { return true }
        #endif
        return !session.isDemo
    }
}

private struct LeaderboardRow: View {
    let place: String
    let isLeader: Bool
    let isMe: Bool
    let name: String
    let avatarName: String
    let username: String
    let course: String?
    let note: String?
    let round: LeaderboardRound
    let metric: LeaderboardMetric

    private let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

    var body: some View {
        HStack(spacing: 12) {
            Text(place)
                .font(Theme.score(.title3))
                .foregroundStyle(isLeader ? Theme.pine : .secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 32)
            Avatar(name: avatarName, seed: username, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    if isLeader {
                        Image(systemName: "trophy.fill").font(.caption).foregroundStyle(Theme.flag)
                            .accessibilityLabel("Leader")
                    }
                }
                Text([course, round.playedAt.feedLabel].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let note {
                    Text(note).font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 0) {
                Text(round.score(metric).map { "\($0)" } ?? "–")
                    .font(Theme.score(.title2))
                    .foregroundStyle(Theme.ink)
                if let toPar = round.toPar(metric) {
                    Text(RoundMetrics.toParLabel(toPar)).font(Theme.score(.caption)).foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
        .background(Theme.card, in: shape)
        .overlay { if isMe { shape.strokeBorder(Theme.pine, lineWidth: 1.5) } }
        .accessibilityElement(children: .combine)
    }
}

/// A friend's post opened from the leaderboard.
struct LeaderboardPostView: View {
    @State var item: FeedItem
    let myID: UUID

    var body: some View {
        PostDetailView(item: $item, myID: myID)
    }
}

/// "Share your net score", which also updates the rounds already shared.
struct ShareNetToggle: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var social: SocialSession
    @Environment(\.modelContext) private var context
    @AppStorage(NetSharing.key) private var isOn = false
    @State private var saving = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Share your net score", isOn: Binding(get: { isOn }, set: { on in Task { await change(to: on) } }))
                .disabled(saving)
            Text("Adds your net score and course handicap to rounds you share, including the past week's, so friends can rank you by net. Turning it off removes them from every post.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            if let errorMessage {
                Text(errorMessage).font(.footnote).foregroundStyle(.red)
            }
        }
    }

    /// Puts the switch back if the posts couldn't be updated, so it never
    /// says the handicap is hidden while a post still shows it.
    private func change(to on: Bool) async {
        saving = true
        defer { saving = false }
        errorMessage = nil
        isOn = on
        do {
            let start = WeeklyLeaderboard.start()
            let rounds: [StoredRound] = try session.isDemo || !on ? [] : context.fetch(FetchDescriptor<StoredRound>(
                predicate: #Predicate { $0.date >= start }))
            try await social.updateSharedNet(on, rounds: rounds.map(\.facts))
        } catch {
            isOn = !on
            errorMessage = "Couldn't update your shared rounds. \(error.localizedDescription)"
        }
    }
}

/// The same switch in Settings.
struct ShareNetSection: View {
    var body: some View {
        Section("Leaderboard") { ShareNetToggle() }
    }
}

extension FeedItem {
    var roundSummary: RoundSummary? {
        if case .round(let summary) = body { return summary }
        return nil
    }
}
