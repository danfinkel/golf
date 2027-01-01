import SwiftData
import SwiftUI
import TrackManKit

/// The ways to bring in your own golf, on the first screen and from sample
/// data. Files lead: TrackMan is optional.
struct AddGolfOptions: View {
    var isSaving = false
    let onFiles: () -> Void
    let onTrackMan: () -> Void
    let onTyped: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            row("I have files", "Garmin R10, other apps, spreadsheets", "doc.badge.plus", action: onFiles)
            Divider().padding(.leading, 62)
            row("I use TrackMan", "Sign in and sync your history", "arrow.triangle.2.circlepath", busy: isSaving, action: onTrackMan)
            Divider().padding(.leading, 62)
            row("I'm starting fresh", "Type in your last round", "square.and.pencil", action: onTyped)
        }
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
        .disabled(isSaving)
    }

    private func row(_ title: String, _ detail: String, _ symbol: String, busy: Bool = false,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .foregroundStyle(Theme.pine)
                    .frame(width: 34, height: 34)
                    .background(Theme.ground, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).foregroundStyle(Theme.ink)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if busy {
                    ProgressView()
                } else {
                    Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(detail)
    }
}

/// "Add your golf", opened from sample data. The samples are removed only
/// once an import or a sign-in has gone through.
struct AddGolfSheet: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var sync: SyncService
    /// Runs once the player's own golf is in, or on its way.
    let onAdded: () -> Void
    @State private var showImport = false
    @State private var showLogin = false
    @State private var typingRound = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    AddGolfOptions(isSaving: isSaving, onFiles: { showImport = true }, onTrackMan: {
                        errorMessage = nil
                        showLogin = true
                    }, onTyped: { typingRound = true })
                    if let errorMessage {
                        Text(errorMessage).font(.footnote).foregroundStyle(.red)
                    }
                    Text("The sample rounds and sessions are removed when yours are added.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding()
            }
            .background(Theme.ground.ignoresSafeArea())
            .navigationTitle("Add your golf")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(isSaving)
                }
            }
        }
        .interactiveDismissDisabled(isSaving)
        .sheet(isPresented: $showImport) {
            ImportView(sync: sync, doneTitle: "Open my dashboards") {
                dismiss()
                onAdded()
            }
            .themed()
        }
        .sheet(isPresented: $typingRound) {
            AddRoundView(sync: sync) {
                dismiss()
                onAdded()
            }
            .themed()
        }
        .sheet(isPresented: $showLogin) {
            TrackManLoginSheet(
                onTokens: { tokens in signIn(with: tokens) },
                onError: { error in
                    showLogin = false
                    errorMessage = error.localizedDescription
                }
            )
        }
    }

    private func signIn(with tokens: TokenSet) {
        showLogin = false
        isSaving = true
        Task {
            do {
                try await session.completeSignIn(with: tokens)
                sync.clearSamples(context: context)
                isSaving = false
                dismiss()
                onAdded()
                await sync.sync(session: session, context: context)
            } catch {
                isSaving = false
                errorMessage = error.localizedDescription
            }
        }
    }
}

/// Says the golf on screen is made up, with the way to your own.
struct SampleDataBanner: View {
    @EnvironmentObject private var router: TabRouter

    private var isHidden: Bool {
        #if DEBUG
        // The App Store screenshots show the dashboards without it.
        return UserDefaults.standard.bool(forKey: "hideSampleBanner")
        #else
        return false
        #endif
    }

    var body: some View {
        if !isHidden {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("This is sample golf").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text("Made up, so you can look around").font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button("Add mine") { router.addGolf() }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .background(Theme.flag.opacity(0.18), in: RoundedRectangle(cornerRadius: 26))
            .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(Theme.flag.opacity(0.7)))
        }
    }
}

/// Home's "where to look first" on sample data.
struct SampleTipsCard: View {
    let latestRound: StoredRound?

    var body: some View {
        DashboardCard(title: "Three things to try", subtitle: "What your own golf could show you",
                      headline: nil, showsChevron: false) {
            VStack(spacing: 0) {
                NavigationLink { StrokesDetailView() } label: { row("See where the strokes go", "chart.bar.xaxis") }
                if let latestRound {
                    Divider()
                    NavigationLink { RoundDetailView(round: latestRound) } label: { row("Open a round and its hole maps", "flag.fill") }
                }
                Divider()
                NavigationLink { ClubsView() } label: { row("Check how far each club carries", "figure.golf") }
            }
            .buttonStyle(.plain)
        }
    }

    private func row(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Theme.pine).frame(width: 24)
            Text(title).font(.subheadline).foregroundStyle(Theme.ink)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }
}

/// Home while nothing has come from TrackMan yet: the first sync running,
/// failed, or finished with nothing in the account.
struct FirstSyncCard: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var router: TabRouter
    @Environment(\.modelContext) private var context
    @ObservedObject var sync: SyncService

    var body: some View {
        if let error = sync.lastError, !sync.isSyncing {
            DashboardCard(title: "Couldn't load your golf", subtitle: error, headline: nil, showsChevron: false) {
                Button("Try again") {
                    Task { await sync.sync(session: session, context: context) }
                }
                .buttonStyle(.borderedProminent)
            }
        } else if sync.isSyncing || sync.lastSynced == nil {
            DashboardCard(title: "Getting your golf from TrackMan", subtitle: "The first time takes longest, because it's your whole history.",
                          headline: nil, showsChevron: false) {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(sync.progress ?? "Your dashboards fill in as it arrives.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            DashboardCard(title: "No golf in your TrackMan account yet", subtitle: "Play or practice signed in to TrackMan, then pull down here.",
                          headline: nil, showsChevron: false) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("You can also add your own rounds and practice. Syncing stays on.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button {
                        router.addingRound = true
                    } label: {
                        Label("Add a round by hand", systemImage: "square.and.pencil")
                    }
                    .buttonStyle(.bordered)
                    Button {
                        router.importingFiles = true
                    } label: {
                        Label("Import files", systemImage: "doc.badge.plus")
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }
}
