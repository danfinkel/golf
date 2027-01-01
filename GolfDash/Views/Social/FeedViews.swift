import SwiftUI
import TrackManKit

/// Posts from people you follow, newest round first, a leaderboard of the
/// week's best rounds, and your challenges. Your own posts aren't in the list: you share or
/// unshare a round or session from its own page.
struct FeedView: View {
    @EnvironmentObject private var social: SocialSession
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var challenges: ChallengeStore
    @Environment(\.modelContext) private var context
    let profile: SocialProfile
    @State private var items: [FeedItem] = []
    @State private var loading = false
    @State private var reachedEnd = false
    @State private var loadError: String?
    @State private var requests: [GolferSummary] = []
    @State private var showingRequests = false
    @State private var reporting: FeedItem?
    /// How many golfers you follow; nil until loaded. At zero the empty
    /// feed says to find friends.
    @State private var following: Int?
    @State private var section = FeedSection.posts
    /// What friends posted in the past week; nil until loaded.
    @State private var week: [FeedItem]?
    @State private var weekError: String?
    /// A challenge just accepted or taken on, to open.
    @State private var opened: ChallengeRoute?
    @State private var takingOn: UUID?
    @State private var takeOnError: String?

    private enum FeedSection: String, CaseIterable, Identifiable {
        case posts = "Posts", leaderboard = "Leaderboard", compete = "Compete"
        var id: Self { self }
    }

    var body: some View {
        List {
            Picker("Show", selection: $section) {
                ForEach(FeedSection.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            switch section {
            case .posts: posts
            case .leaderboard: LeaderboardRows(profile: profile, week: week, loadError: weekError)
            case .compete: ChallengeRows(me: profile.id) { opened = ChallengeRoute(id: $0) }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .refreshable { await refresh() }
        .task { if items.isEmpty { await reload() } }
        .task(id: section) {
            if section == .leaderboard { await loadWeek() }
            if section == .compete { await refreshChallenges() }
        }
        // Following or approving someone changes what the feed holds.
        .onChange(of: social.followsVersion) {
            week = nil
            Task { await refresh() }
        }
        .onAppear {
            // Back from Find golfers: update the empty feed's message.
            if following == 0 { Task { await refreshFollowing() } }
        }
        .navigationDestination(for: UUID.self) { id in
            if let index = items.firstIndex(where: { $0.id == id }) {
                PostDetailView(item: $items[index], myID: profile.id)
            } else if let post = week?.first(where: { $0.id == id }) {
                // On the leaderboard, but further down the feed than it has loaded.
                LeaderboardPostView(item: post, myID: profile.id)
            }
        }
        .navigationDestination(for: ChallengeRoute.self) { ChallengeDetailView(id: $0.id) }
        .navigationDestination(item: $opened) { ChallengeDetailView(id: $0.id) }
        .alert("Couldn't take it on", isPresented: Binding(get: { takeOnError != nil }, set: { if !$0 { takeOnError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(takeOnError ?? "")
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
    }

    @ViewBuilder private var posts: some View {
        ForEach(challenges.invitations(for: profile.id)) { challenge in
            ChallengeInviteCard(challenge: challenge) { opened = ChallengeRoute(id: $0) }
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        }
        if items.isEmpty && !loading {
            ContentUnavailableView {
                Label("No posts yet", systemImage: "flag.checkered")
            } description: {
                Text(loadError ?? (following == 0
                    ? "Follow golfers you know to see their rounds and practice sessions here."
                    : "Rounds and practice sessions from golfers you follow show up here once they share them."))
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
        ForEach($items) { item in
            postRow(item)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        }
        if loading {
            ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
        }
    }

    private func postRow(_ item: Binding<FeedItem>) -> some View {
        let post = item.wrappedValue
        return ZStack {
            NavigationLink(value: post.id) { EmptyView() }.opacity(0)
            PostCard(item: item, isMine: false, takeOn: takeOnAction(post))
        }
        .onAppear {
            if post.id == items.last?.id { Task { await loadMore() } }
        }
        .contextMenu {
            Button("Report post", systemImage: "flag") { reporting = post }
        }
    }

    /// The server leaves your own posts out; this keeps them out until
    /// that change is deployed.
    private func othersOnly(_ page: [FeedItem]) -> [FeedItem] {
        page.filter { $0.ownerID != profile.id }
    }

    /// "Take it on" for a whole nine or eighteen at a named course, or the
    /// way back to the challenge it already started.
    private func takeOnAction(_ post: FeedItem) -> TakeOnAction? {
        guard let round = post.roundSummary, round.holesPlayed == 9 || round.holesPlayed == 18,
              round.gross != nil, round.course?.isEmpty == false else { return nil }
        if let open = challenges.open(for: post, me: profile.id) {
            return TakeOnAction(title: "You've taken this on", isBusy: false) { opened = ChallengeRoute(id: open.id) }
        }
        return TakeOnAction(title: "Take it on", isBusy: takingOn != nil) { Task { await takeOn(post) } }
    }

    private func takeOn(_ post: FeedItem) async {
        takingOn = post.id
        defer { takingOn = nil }
        do {
            let id = try await social.takeOn(post)
            await refreshChallenges()
            opened = ChallengeRoute(id: id)
            ChallengeNotifier.shared.askPermission()
        } catch {
            takeOnError = error.localizedDescription
        }
    }

    private func refreshChallenges() async {
        await challenges.refresh(social: social, context: context, isDemo: session.isDemo)
    }

    private func refresh() async {
        await reload()
        await refreshChallenges()
        if section == .leaderboard { await loadWeek() }
    }

    private func loadWeek() async {
        do {
            let page = try await social.feedItems(since: WeeklyLeaderboard.start())
            week = othersOnly(page)
            weekError = nil
        } catch {
            // Switching back to Posts cancels it, which isn't worth a message.
            guard !Task.isCancelled else { return }
            weekError = error.localizedDescription
        }
    }

    private func reload() async {
        loading = true
        defer { loading = false }
        requests = (try? await social.followRequests()) ?? requests
        await refreshFollowing()
        do {
            let page = try await social.feedPage()
            items = othersOnly(page)
            reachedEnd = page.count < SocialSession.feedPageSize
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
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
            items += othersOnly(page).filter { !known.contains($0.id) }
            reachedEnd = page.count < SocialSession.feedPageSize
        }
    }
}

/// The button under a friend's round that starts a challenge over it.
struct TakeOnAction {
    let title: String
    let isBusy: Bool
    let run: () -> Void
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
    var takeOn: TakeOnAction?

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
            if let takeOn {
                Button(action: takeOn.run) {
                    Label(takeOn.title, systemImage: "flag.2.crossed")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.pine)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(Theme.pine.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.borderless)
                .disabled(takeOn.isBusy)
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
            }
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
                if let net = r.net {
                    Text("Net \(net)\(r.courseHandicap.map { " · course handicap \(Format.handicap($0))" } ?? "")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
