import SwiftData
import SwiftUI
import TrackManKit

/// What is being shared.
enum ShareSubject {
    case round(StoredRound)
    case session(StoredActivity, shots: [ShotSample])
}

/// A toolbar button that opens the share sheet, or says it's shared.
struct ShareToFeedButton: View {
    @EnvironmentObject private var social: SocialSession
    let subject: ShareSubject
    @State private var showSheet = false

    private var alreadyShared: Bool {
        switch subject {
        case .round(let round): return round.sharedPostID != nil
        case .session(let activity, _): return activity.sharedPostID != nil
        }
    }

    var body: some View {
        if social.profile != nil {
            Button {
                showSheet = true
            } label: {
                Label(alreadyShared ? "Shared" : "Share", systemImage: alreadyShared ? "checkmark.circle" : "square.and.arrow.up")
            }
            .sheet(isPresented: $showSheet) {
                ShareToFeedSheet(subject: subject)
                    .themed()
            }
        }
    }
}

/// Preview exactly what friends will see, then choose a caption and who sees it.
struct ShareToFeedSheet: View {
    @EnvironmentObject private var social: SocialSession
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let subject: ShareSubject
    @State private var caption = ""
    @State private var visibility: PostVisibility = .followers
    @State private var includeHoles = true
    @State private var sharing = false
    @State private var removing = false
    @State private var confirmRemove = false
    @State private var errorMessage: String?

    /// The post this round or session is already shared as, if any.
    private var sharedPostID: UUID? {
        switch subject {
        case .round(let round): return round.sharedPostID.flatMap(UUID.init(uuidString:))
        case .session(let activity, _): return activity.sharedPostID.flatMap(UUID.init(uuidString:))
        }
    }

    private var preview: PostBody {
        switch subject {
        case .round(let round):
            let options = SharingOptions(includeHandicap: NetSharing.isOn, includeHoles: includeHoles)
            return PostSummaries.round(round.facts, options: options).map(PostBody.round) ?? .unknown
        case .session(let activity, let shots):
            return .practice(PostSummaries.practice(kind: activity.label, shots: shots))
        }
    }

    private var isRound: Bool {
        if case .round = subject { return true }
        return false
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    PostSummaryView(body: preview, compact: false)
                } header: {
                    Text("Friends will see")
                } footer: {
                    Text(isRound && NetSharing.isOn
                         ? "Only this summary is shared, with your net score and course handicap. Your individual shots stay on this phone."
                         : "Only this summary is shared. Your individual shots and your handicap stay on this phone.")
                }
                Section {
                    TextField("Add a caption", text: $caption, axis: .vertical)
                        .lineLimit(1...5)
                    Picker("Who can see it", selection: $visibility) {
                        ForEach(PostVisibility.allCases, id: \.self) { option in
                            Label(option.label, systemImage: option.symbol).tag(option)
                        }
                    }
                    if isRound {
                        Toggle("Include hole-by-hole scores", isOn: $includeHoles)
                    }
                }
                if sharedPostID != nil {
                    Section {
                        Button("Remove from feed", role: .destructive) { confirmRemove = true }
                            .disabled(removing || sharing)
                    } footer: {
                        Text("Already shared. Share again to update the post, or remove it so friends no longer see it.")
                    }
                }
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(.red) }
                }
            }
            .confirmationDialog("Remove this post from the feed?", isPresented: $confirmRemove, titleVisibility: .visible) {
                Button("Remove post", role: .destructive) { Task { await remove() } }
            } message: {
                Text("Its kudos and comments are removed too.")
            }
            .navigationTitle("Share to feed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if sharing {
                        ProgressView()
                    } else {
                        Button("Share") { Task { await share() } }
                            .disabled(preview == .unknown)
                    }
                }
            }
            .onAppear {
                if let profile = social.profile { visibility = profile.defaultVisibility }
            }
        }
    }

    private func remove() async {
        guard let id = sharedPostID else { return }
        removing = true
        defer { removing = false }
        errorMessage = nil
        do {
            try await social.deletePost(id)
            switch subject {
            case .round(let round): round.sharedPostID = nil
            case .session(let activity, _): activity.sharedPostID = nil
            }
            try? context.save()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func share() async {
        sharing = true
        defer { sharing = false }
        errorMessage = nil
        let text = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            switch subject {
            case .round(let round):
                let id = try await social.share(round: round.facts, visibility: visibility,
                                                caption: text.isEmpty ? nil : text, includeHoles: includeHoles)
                round.sharedPostID = id.uuidString
            case .session(let activity, let shots):
                let id = try await social.share(sessionID: activity.id, date: activity.date,
                                                kind: activity.label, shots: shots,
                                                visibility: visibility, caption: text.isEmpty ? nil : text)
                activity.sharedPostID = id.uuidString
            }
            try? context.save()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
