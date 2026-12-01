import SwiftData
import SwiftUI

/// The signed-in app: a tab bar along the bottom. More tabs (irons, putting,
/// other apps) slot in here later.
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
            DriverView(sync: sync)
                .tabItem { Label("Driver", systemImage: "figure.golf") }
            RoundsView(sync: sync)
                .tabItem { Label("Rounds", systemImage: "flag.fill") }
            BagView(sync: sync)
                .tabItem { Label("Bag", systemImage: "bag.fill") }
            SocialTab()
                .tabItem { Label("Feed", systemImage: "person.2.fill") }
        }
        .tint(Theme.pine)
        // Auto-share runs after each sync, and once the feed account loads.
        .onChange(of: sync.lastSynced) { Task { await social.autoShare(context: context) } }
        .onChange(of: social.profile?.id) { Task { await social.autoShare(context: context) } }
        .task {
            let stale = sync.lastSynced.map { Date().timeIntervalSince($0) > 15 * 60 } ?? true
            if stale || rounds.isEmpty {
                await sync.sync(session: session, context: context)
            }
        }
    }
}
