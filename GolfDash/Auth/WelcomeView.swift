import SwiftUI
import TrackManKit

/// The first screen: where should your golf data come from? Sync with
/// TrackMan, bring your own CSV files, or look around on sample data.
struct WelcomeView: View {
    @EnvironmentObject private var session: AppSession
    /// Only stores what's imported here; the tabs make their own when they open.
    @StateObject private var importer = SyncService()
    @State private var showLogin = false
    @State private var showImport = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            AppMark()
                .frame(width: 120, height: 120)
                .shadow(color: .black.opacity(0.18), radius: 10, y: 6)
            Text("D-Plane")
                .font(Theme.display())
                .foregroundStyle(Theme.ink)
            Text(session.sessionEnded
                 ? "Your TrackMan session ended. Sign in again to pick up where you left off."
                 : "Your rounds, practice sessions and progress, as simple dashboards. Where should your golf data come from?")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Spacer()
            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
            Button {
                errorMessage = nil
                showLogin = true
            } label: {
                if isSaving {
                    ProgressView().frame(maxWidth: .infinity)
                } else {
                    Label("Sync with TrackMan", systemImage: "arrow.triangle.2.circlepath").frame(maxWidth: .infinity)
                }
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
            // Not after a session ended: sample data would replace the
            // rounds and sessions still on the phone.
            if !session.sessionEnded {
                Button("Try with sample data") { session.startDemo() }
                    .controlSize(.large)
                    .disabled(isSaving)
            }
            Text("Syncing signs in on TrackMan's own page; this app never sees your password. Your own files are CSVs, and need no account. You can switch any time in Settings.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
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
        .sheet(isPresented: $showImport) {
            ImportView(sync: importer, doneTitle: "Open my dashboards") { session.useFiles() }
                .themed()
        }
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
