import SwiftUI
import TrackManKit

/// Search golfers by username.
struct FindGolfersView: View {
    @EnvironmentObject private var social: SocialSession
    @State private var text = ""
    @State private var results: [GolferSummary] = []
    @State private var searched = false

    var body: some View {
        List {
            ForEach(results) { golfer in
                NavigationLink {
                    GolferProfileView(golfer: golfer)
                } label: {
                    GolferRow(golfer: golfer)
                }
            }
            if searched && results.isEmpty {
                Text("No golfers start with “\(text)”.").foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle("Find golfers")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Username")
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .task(id: text) {
            // Wait for typing to pause before searching.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            results = (try? await social.searchGolfers(text)) ?? []
            searched = !Username.normalized(text).isEmpty
        }
    }
}

struct GolferRow: View {
    let golfer: GolferSummary

    var body: some View {
        HStack(spacing: 12) {
            Avatar(name: golfer.displayName, seed: golfer.username)
            VStack(alignment: .leading, spacing: 2) {
                Text(golfer.displayName).font(.subheadline.weight(.semibold))
                Text("@\(golfer.username)").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// Another golfer: counts, follow button, block and report.
struct GolferProfileView: View {
    @EnvironmentObject private var social: SocialSession
    @Environment(\.dismiss) private var dismiss
    let golfer: GolferSummary
    @State private var stats: GolferStats?
    @State private var state: FollowState = .none
    @State private var working = false
    @State private var errorMessage: String?
    @State private var confirmBlock = false
    @State private var showReport = false

    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    Avatar(name: golfer.displayName, seed: golfer.username, size: 72)
                    Text(golfer.displayName).font(Theme.display(.title2))
                    Text("@\(golfer.username)").foregroundStyle(.secondary)
                    if let stats {
                        HStack(spacing: 28) {
                            count(stats.posts, "posts")
                            count(stats.followers, "followers")
                            count(stats.following, "following")
                        }
                        .padding(.top, 4)
                    }
                    followButton.padding(.top, 6)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            if state == .requested {
                Section {
                    Text("Request sent. You'll see their posts once they approve it.").foregroundStyle(.secondary)
                }
            }
            if let errorMessage {
                Section { Text(errorMessage).foregroundStyle(.red) }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.ground.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Report @\(golfer.username)", systemImage: "flag") { showReport = true }
                    Button("Block @\(golfer.username)", systemImage: "hand.raised", role: .destructive) { confirmBlock = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("More")
            }
        }
        .confirmationDialog("Block @\(golfer.username)?", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Block", role: .destructive) { Task { await block() } }
        } message: {
            Text("You won't see each other's posts, comments or profiles, and any follows between you are removed. They aren't told.")
        }
        .sheet(isPresented: $showReport) {
            ReportSheet(target: .golfer(golfer.id), subject: "@\(golfer.username)")
                .themed()
        }
        .task { await load() }
    }

    private func count(_ value: Int, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text("\(value)").font(Theme.score(.title3))
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var followButton: some View {
        switch state {
        case .none:
            Button("Follow") { act { state = try await social.follow(golfer.id) } }
                .buttonStyle(.borderedProminent)
                .disabled(working)
        case .requested:
            Button("Requested") { act { try await social.unfollow(golfer.id); state = .none } }
                .buttonStyle(.bordered)
                .disabled(working)
        case .following:
            Button("Following") { act { try await social.unfollow(golfer.id); state = .none } }
                .buttonStyle(.bordered)
                .disabled(working)
        }
    }

    private func load() async {
        state = (try? await social.followState(with: golfer.id)) ?? .none
        stats = try? await social.stats(for: golfer.id)
    }

    private func act(_ work: @escaping () async throws -> Void) {
        working = true
        errorMessage = nil
        Task {
            do { try await work() } catch { errorMessage = error.localizedDescription }
            stats = try? await social.stats(for: golfer.id)
            working = false
        }
    }

    private func block() async {
        do {
            try await social.block(golfer.id)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Follow requests waiting for your approval.
struct FollowRequestsView: View {
    @EnvironmentObject private var social: SocialSession
    @Binding var requests: [GolferSummary]
    @State private var errorMessage: String?

    var body: some View {
        List {
            if requests.isEmpty {
                Text("No requests right now.").foregroundStyle(.secondary)
            }
            ForEach(requests) { golfer in
                HStack {
                    GolferRow(golfer: golfer)
                    Spacer()
                    Button("Approve") { Task { await respond(golfer, approve: true) } }
                        .buttonStyle(.borderedProminent)
                    Button("Decline") { Task { await respond(golfer, approve: false) } }
                        .buttonStyle(.bordered)
                }
                .buttonStyle(.borderless)
            }
            if let errorMessage {
                Text(errorMessage).foregroundStyle(.red)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle("Follow requests")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { requests = (try? await social.followRequests()) ?? requests }
    }

    private func respond(_ golfer: GolferSummary, approve: Bool) async {
        do {
            if approve {
                try await social.approve(golfer.id)
            } else {
                try await social.removeFollower(golfer.id)
            }
            requests.removeAll { $0.id == golfer.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Report a post, comment or golfer. Reports go to the app's owner.
struct ReportSheet: View {
    @EnvironmentObject private var social: SocialSession
    @Environment(\.dismiss) private var dismiss
    let target: SocialSession.ReportTarget
    let subject: String
    @State private var reason = "Spam"
    @State private var details = ""
    @State private var sent = false
    @State private var errorMessage: String?

    private let reasons = ["Spam", "Harassment or bullying", "Inappropriate content", "Fake or misleading", "Something else"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Reason", selection: $reason) {
                        ForEach(reasons, id: \.self) { Text($0) }
                    }
                    TextField("Details (optional)", text: $details, axis: .vertical).lineLimit(2...5)
                } header: {
                    Text("Report \(subject)")
                } footer: {
                    Text("Reports are private. The person isn't told who reported them.")
                }
                if sent {
                    Section { Text("Thanks. Your report was sent.").foregroundStyle(.secondary) }
                }
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Report")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(sent ? "Done" : "Cancel") { dismiss() } }
                if !sent {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Send") { Task { await send() } }
                    }
                }
            }
        }
    }

    private func send() async {
        let text = details.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await social.report(target, reason: text.isEmpty ? reason : "\(reason): \(text)")
            sent = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
