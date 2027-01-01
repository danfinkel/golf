import SwiftUI
import TrackManKit

/// The first screen: what the app shows you, a look around on sample data,
/// and the ways to add your own golf.
struct WelcomeView: View {
    @EnvironmentObject private var session: AppSession
    /// Only stores what's imported here; the tabs make their own when they open.
    @StateObject private var importer = SyncService()
    @State private var showLogin = false
    @State private var showImport = false
    @State private var typingRound = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    AppMark().frame(width: 44, height: 44)
                    Text("D-Plane").font(Theme.display(.title2)).foregroundStyle(Theme.ink)
                }
                .accessibilityElement(children: .combine)
                if session.sessionEnded { signInAgain } else { firstVisit }
                if let errorMessage {
                    Text(errorMessage).font(.footnote).foregroundStyle(.red)
                }
                Text("TrackMan is optional. You sign in on its own page, and this app never sees your password.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                HStack(spacing: 20) {
                    Link("Privacy policy", destination: AppLinks.privacyPolicy)
                    Link("Terms", destination: AppLinks.terms)
                }
                .font(.footnote)
            }
            .frame(maxWidth: 520)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.ground.ignoresSafeArea())
        .task {
            // TrackMan ended the session: reopen the login sheet right away.
            // The saved login usually finishes it with no typing.
            if session.sessionEnded { showLogin = true }
        }
        .sheet(isPresented: $showLogin) {
            TrackManLoginSheet(
                onTokens: { tokens in finish(with: tokens) },
                onError: { error in
                    showLogin = false
                    errorMessage = error.localizedDescription
                }
            )
        }
        .sheet(isPresented: $typingRound) {
            AddRoundView(sync: importer) { session.useFiles() }
                .themed()
        }
        .sheet(isPresented: $showImport) {
            ImportView(sync: importer, doneTitle: "Open my dashboards") { session.useFiles() }
                .themed()
        }
    }

    /// What the app does, a way to look around, then ways to add your golf.
    @ViewBuilder private var firstVisit: some View {
        Text("Know where your strokes go.")
            .font(Theme.display())
            .foregroundStyle(Theme.ink)
        StrokesPreview()
        Button {
            session.startDemo()
        } label: {
            Text("Try with sample data").frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(isSaving)
        Text("Or add your own golf")
            .font(.headline)
            .foregroundStyle(Theme.ink)
            .padding(.top, 4)
        AddGolfOptions(isSaving: isSaving, onFiles: { showImport = true }, onTrackMan: openLogin,
                       onTyped: { typingRound = true })
    }

    /// TrackMan ended the session. No sample data here: it would replace the
    /// rounds and sessions still on the phone.
    @ViewBuilder private var signInAgain: some View {
        Text("Your TrackMan session ended. Sign in again to pick up where you left off.")
            .foregroundStyle(.secondary)
        Button(action: openLogin) {
            Group {
                if isSaving { ProgressView() } else { Label("Sync with TrackMan", systemImage: "arrow.triangle.2.circlepath") }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(isSaving)
        Button {
            showImport = true
        } label: {
            Label("Use my own files", systemImage: "doc.badge.plus").frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .disabled(isSaving)
    }

    private func openLogin() {
        errorMessage = nil
        showLogin = true
    }

    @MainActor
    private func finish(with tokens: TokenSet) {
        showLogin = false
        isSaving = true
        Task { @MainActor in
            defer { isSaving = false }
            do {
                try await session.completeSignIn(with: tokens)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

/// A made-up "Where you lose strokes", so the first screen shows what the app
/// is for before asking for anything.
private struct StrokesPreview: View {
    private static let parts: [(name: String, strokes: Double)] = [
        ("Driving", 1.7), ("Approach", 5.1), ("Short game", 3.8), ("Putting", 3.1),
    ]

    var body: some View {
        DashboardCard(title: "Where you lose strokes", subtitle: "Example, per 18 holes",
                      headline: "Approach", showsChevron: false) {
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                ForEach(Self.parts, id: \.name) { part in
                    GridRow {
                        Text(part.name)
                        GeometryReader { space in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(part.name == "Approach" ? Theme.flag : Theme.fairway)
                                .frame(width: space.size.width * part.strokes / 5.1)
                        }
                        .frame(height: 12)
                        Text("−\(part.strokes.formatted(.number.precision(.fractionLength(1))))").monospacedDigit()
                    }
                }
            }
            .font(.footnote)
            .foregroundStyle(Theme.ink)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Example: where you lose strokes. Approach shots cost this golfer the most.")
    }
}

/// TrackMan's own sign-in page in a sheet, from the first screen or from
/// Settings when switching back to syncing.
struct TrackManLoginSheet: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss
    let onTokens: (TokenSet) -> Void
    let onError: (Error) -> Void

    var body: some View {
        NavigationStack {
            LoginWebView(config: session.config, onTokens: onTokens, onError: onError)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("TrackMan")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                }
        }
        .themed()
    }
}
