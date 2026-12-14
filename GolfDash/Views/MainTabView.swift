import SwiftData
import SwiftUI

/// The signed-in app: five tabs, one per job. Home is what just happened
/// and what's next; Practice is sessions, routines and clubs; Rounds is every
/// round; Progress is whether you're getting better; Feed is friends.
/// Settings is the button at the top right of every tab.
struct MainTabView: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var social: SocialSession
    @Environment(\.modelContext) private var context
    @StateObject private var sync = SyncService()
    @Query private var rounds: [StoredRound]

    var body: some View {
        TabView {
            HomeView(sync: sync)
                .tabItem { Label("Home", systemImage: "house.fill") }
            PracticeTab()
                .tabItem { Label("Practice", systemImage: "figure.golf") }
            RoundsView(sync: sync)
                .tabItem { Label("Rounds", systemImage: "flag.fill") }
            ProgressTab()
                .tabItem { Label("Progress", systemImage: "chart.line.uptrend.xyaxis") }
            SocialTab()
                .tabItem { Label("Feed", systemImage: "person.2.fill") }
        }
        .tint(Theme.pine)
        // Every page can pull to refresh and open Settings with the one sync.
        .environmentObject(sync)
        // Auto-share runs after each sync, and once the feed account loads.
        // Sample data is never auto-shared.
        .onChange(of: sync.lastSynced) {
            guard !session.isDemo else { return }
            Task { await social.autoShare(context: context) }
        }
        .onChange(of: social.profile?.id) {
            guard !session.isDemo else { return }
            Task { await social.autoShare(context: context) }
        }
        .task {
            let stale = sync.lastSynced.map { Date().timeIntervalSince($0) > 15 * 60 } ?? true
            if stale || rounds.isEmpty {
                await sync.sync(session: session, context: context)
            }
        }
    }
}
