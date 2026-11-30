import SwiftUI
import TrackManKit

/// Your posts and those of people you follow, newest round first.
struct FeedView: View {
    @EnvironmentObject private var social: SocialSession
    let profile: SocialProfile
    @State private var items: [FeedItem] = []
    @State private var loading = false
    @State private var reachedEnd = false
    @State private var loadError: String?
    @State private var showAccount = false

    var body: some View {
        List {
            if items.isEmpty && !loading {
                ContentUnavailableView {
                    Label("No posts yet", systemImage: "flag.checkered")
                } description: {
                    Text(loadError ?? "Share a round from the Rounds tab, or a practice session from a day on the Home calendar, and it shows up here.")
                }
                .listRowBackground(Color.clear)
            }
            ForEach($items) { $item in
                ZStack {
                    NavigationLink(value: item.id) { EmptyView() }.opacity(0)
                    PostCard(item: $item, isMine: item.ownerID == profile.id)
                }
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .onAppear {
                    if item.id == items.last?.id { Task { await loadMore() } }
                }
                .contextMenu {
                    if item.ownerID == profile.id {
                        Button("Delete post", systemImage: "trash", role: .destructive) {
                            Task { await delete(item) }
                        }
                    }
                }
            }
            if loading {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .refreshable { await reload() }
        .task { if items.isEmpty { await reload() } }
        .navigationDestination(for: UUID.self) { id in
            if let index = items.firstIndex(where: { $0.id == id }) {
                PostDetailView(item: $items[index], myID: profile.id)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showAccount = true } label: { Image(systemName: "person.crop.circle") }
                    .accessibilityLabel("Your feed account")
            }
        }
        .sheet(isPresented: $showAccount) {
            NavigationStack { SocialAccountView(profile: profile) }
        }
    }

    private func reload() async {
        loading = true
        defer { loading = false }
        do {
            items = try await social.feedPage()
            reachedEnd = items.count < SocialSession.feedPageSize
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func loadMore() async {
        guard !loading, !reachedEnd, let last = items.last else { return }
        loading = true
        defer { loading = false }
        if let page = try? await social.feedPage(after: last) {
            let known = Set(items.map(\.id))
            items += page.filter { !known.contains($0.id) }
            reachedEnd = page.count < SocialSession.feedPageSize
        }
    }

    private func delete(_ item: FeedItem) async {
        do {
            try await social.deletePost(item.id)
            items.removeAll { $0.id == item.id }
        } catch {
            loadError = error.localizedDescription
        }
    }
}

/// One post in the feed: who, what, the headline numbers, kudos and comments.
struct PostCard: View {
    @EnvironmentObject private var social: SocialSession
    @Binding var item: FeedItem
    let isMine: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                Avatar(name: item.displayName)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.displayName).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    HStack(spacing: 4) {
                        Text(item.playedAt, format: .dateTime.month().day().year())
                        Image(systemName: item.visibility.symbol).accessibilityLabel(item.visibility.label)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
            }
            PostSummaryView(body: item.body, compact: true)
            if let caption = item.caption {
                Text(caption).font(.body).foregroundStyle(Theme.ink)
            }
            HStack(spacing: 20) {
                KudosButton(item: $item)
                Label("\(item.commentCount)", systemImage: "bubble.left")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("\(item.commentCount) comments")
                Spacer()
            }
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct KudosButton: View {
    @EnvironmentObject private var social: SocialSession
    @Binding var item: FeedItem

    var body: some View {
        Button {
            toggle()
        } label: {
            Label("\(item.kudosCount)", systemImage: item.kudoed ? "hand.thumbsup.fill" : "hand.thumbsup")
                .font(.subheadline.weight(item.kudoed ? .semibold : .regular))
                .foregroundStyle(item.kudoed ? Theme.pine : .secondary)
        }
        .buttonStyle(.borderless)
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

struct Avatar: View {
    let name: String
    var size: CGFloat = 36

    var body: some View {
        Text(initials)
            .font(.system(size: size * 0.4, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Theme.pine, in: Circle())
            .accessibilityHidden(true)
    }

    private var initials: String {
        name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }
}

/// The numbers of a post, converted to this reader's units.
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
            Text("Update the app to see this post.").font(.footnote).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func roundView(_ r: RoundSummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.course ?? "Course round").font(Theme.display(.title3)).foregroundStyle(Theme.ink)
                    Text([r.tee.map { "\($0) tees" }, r.holesPlayed.map { "\($0) holes" }].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text(r.gross.map { "\($0)" } ?? "–").font(Theme.score(.title)).foregroundStyle(Theme.pine)
                    if let toPar = r.toPar {
                        Text(RoundMetrics.toParLabel(toPar)).font(Theme.score(.subheadline)).foregroundStyle(Theme.ink)
                    }
                }
            }
            HStack(spacing: 0) {
                stat("Putts", r.putts.map { "\($0)" })
                stat("Fairways", fairways(r))
                stat("GIR", r.gir.map { "\($0)" })
                stat("Drive", Format.yards(r.driveAvgM.map(Units.yards(fromMeters:))))
            }
        }
    }

    @ViewBuilder private func practiceView(_ p: PracticeSummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(p.sessionKind ?? "Practice").font(Theme.display(.title3)).foregroundStyle(Theme.ink)
                Spacer()
                Text("\(p.shots) shots").font(Theme.score(.title3)).foregroundStyle(Theme.pine)
            }
            ForEach(Array(p.clubs.prefix(compact ? 3 : p.clubs.count).enumerated()), id: \.offset) { _, club in
                HStack {
                    Text(ClubMetrics.label(club.club))
                    Spacer()
                    Text("\(club.shots)").monospacedDigit().foregroundStyle(.secondary).frame(width: 32, alignment: .trailing)
                    Text(Format.yards(club.avgCarryM.map(Units.yards(fromMeters:))) ?? "–").monospacedDigit().frame(width: 60, alignment: .trailing)
                    Text(Format.mph(club.avgBallSpeedMps.map { $0 * Units.mphPerMetersPerSecond }) ?? "–")
                        .monospacedDigit().foregroundStyle(.secondary).frame(width: 64, alignment: .trailing)
                }
                .font(.subheadline)
            }
            if compact && p.clubs.count > 3 {
                Text("+ \(p.clubs.count - 3) more clubs").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func stat(_ label: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(value ?? "–").font(Theme.score(.headline)).foregroundStyle(Theme.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func fairways(_ r: RoundSummary) -> String? {
        guard let hit = r.fairways?.hit else { return nil }
        let total = hit + (r.fairways?.left ?? 0) + (r.fairways?.right ?? 0)
        return total > 0 ? "\(hit)/\(total)" : nil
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

    var body: some View {
        List {
            Section {
                PostCard(item: $item, isMine: item.ownerID == myID)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            if case .round(let round) = item.body, let holes = round.holes, !holes.isEmpty {
                Section("Scorecard") {
                    ForEach(holes, id: \.number) { hole in
                        HStack {
                            Text("Hole \(hole.number)")
                            Spacer()
                            Text(hole.par.map { "Par \($0)" } ?? "").foregroundStyle(.secondary)
                            Text(hole.score.map { "\($0)" } ?? "–").font(Theme.score(.body)).frame(width: 32, alignment: .trailing)
                        }
                    }
                }
            }
            if case .practice(let practice) = item.body, practice.clubs.count > 3 {
                Section("All clubs") {
                    PostSummaryView(body: item.body, compact: false)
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

/// Who you're signed in as, your privacy defaults, and sign out.
struct SocialAccountView: View {
    @EnvironmentObject private var social: SocialSession
    @Environment(\.dismiss) private var dismiss
    let profile: SocialProfile

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    Avatar(name: profile.displayName, size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.displayName).font(.headline)
                        Text("@\(profile.username)").foregroundStyle(.secondary)
                    }
                }
            }
            Section("Privacy") {
                LabeledContent("New followers", value: profile.approveFollowers ? "Need your approval" : "Anyone can follow")
                LabeledContent("New posts", value: profile.defaultVisibility.label)
            }
            Section {
                Button("Sign out of the feed", role: .destructive) {
                    Task {
                        await social.signOut()
                        dismiss()
                    }
                }
            } footer: {
                Text("This signs out of the social feed only. Your TrackMan dashboards stay signed in.")
            }
        }
        .navigationTitle("Account")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
    }
}
