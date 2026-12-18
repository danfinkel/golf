import SwiftData
import SwiftUI
import TrackManKit

/// Your posts and those of people you follow, newest round first, with
/// your own rounds and practice sessions that you haven't shared yet mixed
/// in by date. Only you see those until you share them.
struct FeedView: View {
    @EnvironmentObject private var social: SocialSession
    @Environment(\.modelContext) private var context
    @AppStorage(LocalActivityFeed.showKey) private var showUnshared = true
    let profile: SocialProfile
    @State private var items: [FeedItem] = []
    @State private var unshared: [LocalActivity] = []
    @State private var loading = false
    @State private var reachedEnd = false
    @State private var loadError: String?
    @State private var requests: [GolferSummary] = []
    @State private var showingRequests = false
    @State private var reporting: FeedItem?
    @State private var sharing: LocalActivity?
    /// How many golfers you follow; nil until loaded. At zero the feed
    /// leads with a nudge to find friends.
    @State private var following: Int?

    /// A post from the server, or your own activity that isn't posted yet.
    private enum Entry: Identifiable {
        case post(UUID)
        case local(LocalActivity)

        var id: String {
            switch self {
            case .post(let id): return "post:\(id)"
            case .local(let activity): return activity.id
            }
        }
    }

    /// Posts and unshared activity, newest first. Unshared activity older
    /// than the last loaded post waits for the next page, so it doesn't
    /// jump ahead of posts that haven't loaded yet.
    private var entries: [Entry] {
        let cutoff = reachedEnd ? Date.distantPast : (items.last?.playedAt ?? .distantPast)
        let locals = showUnshared ? unshared.filter { $0.date >= cutoff } : []
        var merged: [(Date, Entry)] = items.map { ($0.playedAt, .post($0.id)) }
        merged += locals.map { ($0.date, .local($0)) }
        return merged.sorted { $0.0 > $1.0 }.map { $0.1 }
    }

    var body: some View {
        List {
            if entries.isEmpty && !loading {
                ContentUnavailableView {
                    Label("No posts yet", systemImage: "flag.checkered")
                } description: {
                    Text(loadError ?? "Your finished rounds and practice sessions show up here once they sync, along with posts from golfers you follow.")
                } actions: {
                    NavigationLink {
                        FindGolfersView()
                    } label: {
                        Label("Find friends", systemImage: "person.badge.plus")
                    }
                    .buttonStyle(.borderedProminent)
                }
                .listRowBackground(Color.clear)
            }
            if following == 0 && !entries.isEmpty {
                FindFriendsPrompt()
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            ForEach(entries) { entry in
                Group {
                    switch entry {
                    case .post(let id):
                        if let index = items.firstIndex(where: { $0.id == id }) {
                            postRow($items[index])
                        }
                    case .local(let activity):
                        UnsharedActivityCard(activity: activity) { sharing = activity }
                    }
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
            if loading {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .refreshable { await reload() }
        .task { if items.isEmpty { await reload() } }
        // Following or approving someone changes what the feed holds.
        .onChange(of: social.followsVersion) { Task { await reload() } }
        .onAppear {
            refreshUnshared()
            // Back from Find golfers: drop the prompt once you follow someone.
            if following == 0 { Task { await refreshFollowing() } }
        }
        .navigationDestination(for: UUID.self) { id in
            if let index = items.firstIndex(where: { $0.id == id }) {
                PostDetailView(item: $items[index], myID: profile.id)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink {
                    FindGolfersView()
                } label: {
                    Image(systemName: "person.badge.plus")
                }
                .accessibilityLabel("Find golfers")
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !requests.isEmpty {
                    Button {
                        showingRequests = true
                    } label: {
                        Image(systemName: "person.crop.circle.badge.questionmark")
                            .overlay(alignment: .topTrailing) {
                                Text("\(requests.count)")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.white)
                                    .padding(4)
                                    .background(.red, in: Circle())
                                    .offset(x: 8, y: -8)
                            }
                    }
                    .accessibilityLabel("\(requests.count) follow requests")
                }
            }
        }
        // Kept off the toolbar button, which disappears once the last
        // request is answered, so the screen stays open for Follow back.
        .navigationDestination(isPresented: $showingRequests) {
            FollowRequestsView(requests: $requests)
        }
        .sheet(item: $reporting) { item in
            ReportSheet(target: .post(item.id), subject: "this post by @\(item.username)")
                .themed()
        }
        .sheet(item: $sharing, onDismiss: { Task { await reload() } }) { activity in
            ShareToFeedSheet(subject: activity.subject)
        }
    }

    private func postRow(_ item: Binding<FeedItem>) -> some View {
        let post = item.wrappedValue
        return ZStack {
            NavigationLink(value: post.id) { EmptyView() }.opacity(0)
            PostCard(item: item, isMine: post.ownerID == profile.id)
        }
        .onAppear {
            if post.id == items.last?.id { Task { await loadMore() } }
        }
        .contextMenu {
            if post.ownerID == profile.id {
                Button("Delete post", systemImage: "trash", role: .destructive) {
                    Task { await delete(post) }
                }
            } else {
                Button("Report post", systemImage: "flag") { reporting = post }
            }
        }
    }

    private func refreshUnshared() {
        unshared = LocalActivityFeed.unshared(context: context, posted: items, myID: profile.id)
    }

    private func reload() async {
        loading = true
        defer { loading = false }
        requests = (try? await social.followRequests()) ?? requests
        await refreshFollowing()
        do {
            items = try await social.feedPage()
            reachedEnd = items.count < SocialSession.feedPageSize
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
        refreshUnshared()
    }

    private func refreshFollowing() async {
        if let stats = try? await social.stats(for: profile.id) { following = stats.following }
    }

    private func loadMore() async {
        guard !loading, !reachedEnd, let last = items.last else { return }
        loading = true
        defer { loading = false }
        if let page = try? await social.feedPage(after: last) {
            let known = Set(items.map(\.id))
            items += page.filter { !known.contains($0.id) }
            reachedEnd = page.count < SocialSession.feedPageSize
            refreshUnshared()
        }
    }

    private func delete(_ item: FeedItem) async {
        do {
            try await social.deletePost(item.id)
            items.removeAll { $0.id == item.id }
            LocalActivityFeed.forgetPost(item.id, context: context)
            refreshUnshared()
        } catch {
            loadError = error.localizedDescription
        }
    }
}

/// The first thing a new member sees above their own activity: the feed
/// is only social once you follow someone.
private struct FindFriendsPrompt: View {
    var body: some View {
        // A hidden link under the card, so the List doesn't add its own chevron.
        ZStack {
            NavigationLink { FindGolfersView() } label: { EmptyView() }.opacity(0)
            HStack(spacing: 14) {
                Image(systemName: "person.badge.plus")
                    .font(.title2)
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(Theme.pine, in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text("Find your friends")
                        .font(.headline)
                        .foregroundStyle(Theme.ink)
                    Text("Follow golfers you know to see their rounds here. Everyone on the app is listed, or search by name.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(16)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

/// One post in the feed: who, what, the headline numbers, kudos and comments.
/// Rounds get a dark green header with the score; practice sessions get a
/// blue range panel with carry bars, so the two read differently at a glance.
struct PostCard: View {
    @Binding var item: FeedItem
    let isMine: Bool
    /// The feed shows a hole strip and the top clubs; a post's own page
    /// shows the full scorecard and every club below the card instead.
    var compact = true

    private let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 12)
            if let caption = item.caption {
                Text(caption)
                    .font(.body)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 12)
            }
            PostSummaryView(body: item.body, compact: compact)
            Divider().padding(.horizontal, 14)
            footer
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
        }
        .background(Theme.card, in: shape)
        .clipShape(shape)
        .shadow(color: Theme.ink.opacity(0.08), radius: 6, y: 2)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            Avatar(name: item.displayName, seed: item.username, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(isMine ? "You" : item.displayName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                Text("\(item.kindPhrase) · \(item.playedAt.feedLabel)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            PostKindBadge(body: item.body)
        }
    }

    private var footer: some View {
        HStack(spacing: 20) {
            KudosButton(item: $item)
            Label("\(item.commentCount)", systemImage: item.commentCount > 0 ? "bubble.left.fill" : "bubble.left")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityLabel("\(item.commentCount) comments")
            Spacer()
            Image(systemName: item.visibility.symbol)
                .font(.caption)
                .foregroundStyle(.tertiary)
                .accessibilityLabel("Visible to: \(item.visibility.label)")
        }
    }
}

/// Your own round or practice session that isn't posted yet. It looks like
/// one of your posts, with a dashed edge and a Share button in place of
/// kudos and comments, because only you can see it.
struct UnsharedActivityCard: View {
    @EnvironmentObject private var social: SocialSession
    let activity: LocalActivity
    let share: () -> Void

    private let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                Avatar(name: social.profile?.displayName ?? "You", seed: social.profile?.username, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("You")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                    Text("\(activity.kindPhrase) · \(activity.date.feedLabel)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                PostKindBadge(body: activity.body)
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 12)
            PostSummaryView(body: activity.body, compact: true)
            Divider().padding(.horizontal, 14)
            HStack(spacing: 12) {
                Label("Only you can see this", systemImage: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(action: share) {
                    Label("Share", systemImage: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .tint(Theme.pine)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .background(Theme.card, in: shape)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.ink.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        .accessibilityElement(children: .contain)
        .accessibilityHint("Not shared yet. Only you can see it.")
    }
}

/// "Round" in green or "Practice" in blue, top right of a card.
struct PostKindBadge: View {
    let body_: PostBody

    init(body: PostBody) { self.body_ = body }

    var body: some View {
        switch body_ {
        case .round: badge(.round)
        case .practice: badge(.practice)
        case .unknown: EmptyView()
        }
    }

    private func badge(_ kind: ActivityKind) -> some View {
        let tint = kind.tint
        return Label(kind.label, systemImage: kind.symbol)
            .font(.caption.weight(.bold))
            .textCase(.uppercase)
            .tracking(0.4)
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(tint.opacity(0.12), in: Capsule())
    }
}

struct KudosButton: View {
    @EnvironmentObject private var social: SocialSession
    @Binding var item: FeedItem

    var body: some View {
        Button {
            toggle()
        } label: {
            Label {
                Text("\(item.kudosCount)")
                    .foregroundStyle(item.kudoed ? Theme.ink : .secondary)
            } icon: {
                Image(systemName: item.kudoed ? "hands.clap.fill" : "hands.clap")
                    .foregroundStyle(item.kudoed ? Theme.flag : .secondary)
                    .symbolEffect(.bounce, value: item.kudoed)
            }
            .font(.subheadline.weight(item.kudoed ? .semibold : .regular))
        }
        .buttonStyle(.borderless)
        .sensoryFeedback(.success, trigger: item.kudoed) { _, on in on }
        .accessibilityLabel(item.kudoed ? "Remove kudos, \(item.kudosCount) total" : "Give kudos, \(item.kudosCount) total")
    }

    /// Updates at once and puts it back if the server refuses.
    private func toggle() {
        let on = !item.kudoed
        item.kudoed = on
        item.kudosCount += on ? 1 : -1
        let id = item.id
        Task {
            do {
                try await social.setKudos(on, for: id)
            } catch {
                item.kudoed = !on
                item.kudosCount += on ? -1 : 1
            }
        }
    }
}

/// Initials on a color picked from the username, so each golfer keeps the
/// same color everywhere.
struct Avatar: View {
    let name: String
    var seed: String? = nil
    var size: CGFloat = 36

    private static let palette: [Color] = [
        Theme.pine,
        Theme.range,
        Color(red: 0.62, green: 0.38, blue: 0.16),
        Color(red: 0.47, green: 0.31, blue: 0.58),
        Color(red: 0.13, green: 0.47, blue: 0.48),
        Color(red: 0.70, green: 0.27, blue: 0.27),
    ]

    var body: some View {
        Text(initials)
            .font(.system(size: size * 0.4, weight: .bold, design: Theme.design))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: Circle())
            .accessibilityHidden(true)
    }

    private var initials: String {
        name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }

    private var color: Color {
        // A fixed sum rather than hashValue, which changes every launch.
        let key = (seed ?? name).lowercased()
        let sum = key.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return Self.palette[sum % Self.palette.count]
    }
}

/// The numbers of a post, converted to this reader's units. Runs edge to
/// edge inside a card.
struct PostSummaryView: View {
    let body_: PostBody
    let compact: Bool

    init(body: PostBody, compact: Bool) {
        self.body_ = body
        self.compact = compact
    }

    var body: some View {
        switch body_ {
        case .round(let round): roundView(round)
        case .practice(let practice): practiceView(practice)
        case .unknown:
            Text("Update the app to see this post.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(14)
        }
    }

    // MARK: Round

    @ViewBuilder private func roundView(_ r: RoundSummary) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(r.course ?? "Course round")
                        .font(Theme.display(.title2))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    Text(roundSubtitle(r))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.75))
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(r.gross.map { "\($0)" } ?? "–")
                        .font(Theme.score(.largeTitle))
                        .foregroundStyle(.white)
                    if let toPar = r.toPar {
                        Text(RoundMetrics.toParLabel(toPar))
                            .font(Theme.score(.subheadline))
                            .foregroundStyle(Color(red: 0.10, green: 0.16, blue: 0.12))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Theme.flag, in: Capsule())
                    }
                }
                .accessibilityElement(children: .combine)
            }
            .padding(14)
            .background(Theme.roundHeader)

            VStack(alignment: .leading, spacing: 12) {
                if compact, let holes = r.holes, !holes.isEmpty {
                    HoleStrip(holes: holes)
                }
                HStack(spacing: 0) {
                    stat("Putts", r.putts.map { "\($0)" })
                    stat("Fairways", fairways(r))
                    stat("GIR", r.gir.map { "\($0)" })
                    stat("Drive", Format.yards(r.driveAvgM.map(Units.yards(fromMeters:))))
                }
                if let scoring = r.scoring, let line = scoringLine(scoring) {
                    Text(line).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(14)
        }
    }

    private func roundSubtitle(_ r: RoundSummary) -> String {
        let parts = [r.tee.map { "\($0) tees" }, r.holesPlayed.map { "\($0) holes" }, r.yards.map(RoundMetrics.yardageLabel),
                     r.par.map { "Par \($0)" }]
        return parts.compactMap { $0 }.joined(separator: " · ")
    }

    private func scoringLine(_ s: RoundSummary.Scoring) -> String? {
        let parts: [(Int?, String, String)] = [
            (s.eagles, "eagle", "eagles"), (s.birdies, "birdie", "birdies"), (s.pars, "par", "pars"),
            (s.bogeys, "bogey", "bogeys"), (s.doubles, "double", "doubles"), (s.triplesPlus, "triple+", "triples+"),
        ]
        let text = parts.compactMap { entry -> String? in
            let (count, one, many) = entry
            guard let count, count > 0 else { return nil }
            return "\(count) \(count == 1 ? one : many)"
        }
        return text.isEmpty ? nil : text.joined(separator: " · ")
    }

    private func fairways(_ r: RoundSummary) -> String? {
        guard let hit = r.fairways?.hit else { return nil }
        let total = hit + (r.fairways?.left ?? 0) + (r.fairways?.right ?? 0)
        return total > 0 ? "\(hit)/\(total)" : nil
    }

    // MARK: Practice

    @ViewBuilder private func practiceView(_ p: PracticeSummary) -> some View {
        let clubs = Array(p.clubs.prefix(compact ? 4 : p.clubs.count))
        let longest = p.clubs.compactMap(\.avgCarryM).max() ?? 0
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "target")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Theme.range.gradient, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.sessionKind ?? "Practice")
                        .font(Theme.display(.title2))
                        .foregroundStyle(Theme.ink)
                    Text("\(p.clubs.count) \(p.clubs.count == 1 ? "club" : "clubs")")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(p.shots)").font(Theme.score(.largeTitle)).foregroundStyle(Theme.range)
                    Text("shots").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            .padding(14)
            .background(Theme.range.opacity(0.10))

            VStack(alignment: .leading, spacing: 10) {
                if !clubs.isEmpty {
                    HStack {
                        Text("Average carry")
                        Spacer()
                        if let top = p.topBallSpeedMps {
                            Text("Top ball speed \(Format.mph(top * Units.mphPerMetersPerSecond) ?? "–")")
                        }
                    }
                    .font(.caption2.weight(.semibold))
                    .textCase(.uppercase)
                    .tracking(0.4)
                    .foregroundStyle(.secondary)
                }
                ForEach(Array(clubs.enumerated()), id: \.offset) { _, club in
                    CarryBar(club: club, longest: longest)
                }
                if compact && p.clubs.count > clubs.count {
                    Text("+ \(p.clubs.count - clubs.count) more \(p.clubs.count - clubs.count == 1 ? "club" : "clubs")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(14)
        }
    }

    // MARK: Shared

    private func stat(_ label: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2.weight(.semibold))
                .textCase(.uppercase)
                .tracking(0.4)
                .foregroundStyle(.secondary)
            Text(value ?? "–").font(Theme.score(.title3)).foregroundStyle(Theme.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Each hole's score, circled or boxed like a paper card, one row per nine.
private struct HoleStrip: View {
    let holes: [RoundSummary.Hole]

    var body: some View {
        let nines = RoundMetrics.nines(holes.map(\.scorecardHole))
        VStack(spacing: 4) {
            ForEach(Array(nines.enumerated()), id: \.offset) { index, nine in
                HStack(spacing: 0) {
                    Text(nines.count == 2 ? (index == 0 ? "Out" : "In") : "")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, alignment: .leading)
                    ForEach(nine.indices, id: \.self) { i in
                        ScorecardView.ScoreMark(hole: nine[i])
                    }
                    if nine.count < 9 {
                        Spacer(minLength: 0)
                    }
                    Text(RoundMetrics.total(nine, \.grossScore).map { "\($0)" } ?? "")
                        .font(.footnote.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.ink)
                        .frame(width: 26, alignment: .trailing)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Hole by hole scores")
    }
}

/// One club's average carry as a bar, longest club full width.
private struct CarryBar: View {
    let club: PracticeSummary.Club
    let longest: Double

    var body: some View {
        let fraction = longest > 0 ? max(0.04, (club.avgCarryM ?? 0) / longest) : 0
        HStack(spacing: 10) {
            Text(ClubMetrics.label(club.club))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .frame(width: 84, alignment: .leading)
            Capsule()
                .fill(Theme.range.opacity(0.12))
                .frame(height: 10)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(Theme.range.gradient)
                        .scaleEffect(x: fraction, anchor: .leading)
                }
            Text(Format.yards(club.avgCarryM.map(Units.yards(fromMeters:))) ?? "–")
                .font(Theme.score(.subheadline))
                .foregroundStyle(Theme.ink)
                .frame(width: 52, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(ClubMetrics.label(club.club)), \(club.shots) shots, \(Format.yards(club.avgCarryM.map(Units.yards(fromMeters:))) ?? "no") carry")
    }
}

extension RoundSummary.Hole {
    var scorecardHole: Scorecard.Hole {
        Scorecard.Hole(holeNumber: number, par: par, grossScore: score, putts: putts)
    }
}

extension FeedItem {
    /// "Played a round" or "Range session", for the card header.
    var kindPhrase: String {
        switch body {
        case .round(let r): return r.holesPlayed == 9 ? "Played 9 holes" : "Played a round"
        case .practice: return "Practice session"
        case .unknown: return "Posted"
        }
    }
}

extension Date {
    /// Today, Yesterday, a weekday this week, then a short date.
    var feedLabel: String {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: self), to: calendar.startOfDay(for: .now)).day ?? 0
        switch days {
        case ..<1: return "Today"
        case 1: return "Yesterday"
        case 2..<7: return formatted(.dateTime.weekday(.wide))
        default:
            return calendar.isDate(self, equalTo: .now, toGranularity: .year)
                ? formatted(.dateTime.month(.abbreviated).day())
                : formatted(.dateTime.month(.abbreviated).day().year())
        }
    }
}

/// A post with its scorecard and comments.
struct PostDetailView: View {
    @EnvironmentObject private var social: SocialSession
    @Binding var item: FeedItem
    let myID: UUID
    @State private var comments: [PostComment] = []
    @State private var draft = ""
    @State private var sending = false
    @State private var errorMessage: String?
    @State private var reportingComment: PostComment?

    var body: some View {
        List {
            Section {
                PostCard(item: $item, isMine: item.ownerID == myID, compact: false)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            if case .round(let round) = item.body, let holes = round.holes, !holes.isEmpty {
                Section {
                    ScorecardView(holes: holes.map(\.scorecardHole))
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }
            Section("Comments") {
                if comments.isEmpty {
                    Text("No comments yet.").foregroundStyle(.secondary)
                }
                ForEach(comments) { comment in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(comment.author?.displayName ?? "Golfer").font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(comment.createdAt, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.secondary)
                        }
                        Text(comment.body)
                    }
                    .swipeActions {
                        if comment.authorID == myID || item.ownerID == myID {
                            Button("Delete", role: .destructive) { Task { await delete(comment) } }
                        }
                        if comment.authorID != myID {
                            Button("Report") { reportingComment = comment }
                                .tint(.orange)
                        }
                    }
                }
                if let errorMessage {
                    Text(errorMessage).font(.footnote).foregroundStyle(.red)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle(item.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { composer }
        .sheet(item: $reportingComment) { comment in
            ReportSheet(target: .comment(comment.id), subject: "this comment")
                .themed()
        }
        .task { await loadComments() }
        .refreshable { await loadComments() }
    }

    private var composer: some View {
        HStack {
            TextField("Add a comment", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.roundedBorder)
            Button {
                Task { await send() }
            } label: {
                Image(systemName: "arrow.up.circle.fill").font(.title2)
            }
            .disabled(sending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("Send comment")
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func loadComments() async {
        do {
            comments = try await social.comments(for: item.id)
            item.commentCount = comments.count
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func send() async {
        sending = true
        defer { sending = false }
        do {
            try await social.addComment(draft, to: item.id)
            draft = ""
            await loadComments()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func delete(_ comment: PostComment) async {
        do {
            try await social.deleteComment(comment.id)
            await loadComments()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Who you're signed in as, privacy settings, blocked golfers, sign out and delete.
struct SocialAccountView: View {
    @EnvironmentObject private var social: SocialSession
    @Environment(\.dismiss) private var dismiss
    let profile: SocialProfile
    @State private var approveFollowers = true
    @State private var defaultVisibility: PostVisibility = .followers
    @State private var blocked: [GolferSummary] = []
    @State private var confirmDelete = false
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    Avatar(name: profile.displayName, seed: profile.username, size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.displayName).font(.headline)
                        Text("@\(profile.username)").foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                Toggle("Approve new followers", isOn: $approveFollowers)
                Picker("New posts visible to", selection: $defaultVisibility) {
                    ForEach(PostVisibility.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            } header: {
                Text("Privacy")
            } footer: {
                Text("Approving followers means only people you accept see your Followers posts. You can still pick who sees each post when you share it.")
            }
            if !blocked.isEmpty {
                Section("Blocked") {
                    ForEach(blocked) { golfer in
                        HStack {
                            GolferRow(golfer: golfer)
                            Spacer()
                            Button("Unblock") { Task { await unblock(golfer) } }.buttonStyle(.bordered)
                        }
                    }
                }
            }
            if let errorMessage {
                Section { Text(errorMessage).foregroundStyle(.red) }
            }
            Section {
                Button("Sign out of the feed") {
                    Task {
                        await social.signOut()
                        dismiss()
                    }
                }
                Button("Delete feed account", role: .destructive) { confirmDelete = true }
            } footer: {
                Text("Signing out or deleting affects the social feed only. Your TrackMan dashboards and data on this phone stay as they are.")
            }
        }
        .navigationTitle("Feed account")
        .navigationBarTitleDisplayMode(.inline)
        // Saved as you change them: this page is pushed from Settings, so
        // leaving it with Back must not lose a change.
        .onChange(of: approveFollowers) { Task { await savePrivacy() } }
        .onChange(of: defaultVisibility) { Task { await savePrivacy() } }
        .confirmationDialog("Delete your feed account?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete account", role: .destructive) { Task { await deleteAccount() } }
        } message: {
            Text("This permanently deletes your profile, posts, kudos, comments and follows. It can't be undone.")
        }
        .onAppear {
            approveFollowers = profile.approveFollowers
            defaultVisibility = profile.defaultVisibility
        }
        .task { blocked = (try? await social.blockedGolfers()) ?? [] }
    }

    private func savePrivacy() async {
        let saved = social.profile ?? profile
        guard approveFollowers != saved.approveFollowers || defaultVisibility != saved.defaultVisibility else { return }
        do {
            try await social.updatePrivacy(approveFollowers: approveFollowers, defaultVisibility: defaultVisibility)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func unblock(_ golfer: GolferSummary) async {
        do {
            try await social.unblock(golfer.id)
            blocked.removeAll { $0.id == golfer.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteAccount() async {
        do {
            try await social.deleteAccount()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
