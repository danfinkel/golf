import SwiftData
import SwiftUI
import TrackManKit

/// The signed-in app: five tabs, one per job. Home is what just happened
/// and what's next; Rounds is every round on the course; Practice is
/// sessions, routines and clubs; Progress is whether you're getting better; Feed is friends.
/// Settings is the button at the top right of every tab. Each tab keeps its
/// place when you switch away, and tapping the tab you're on goes back to
/// its first page (see `TabRouter`).
struct MainTabView: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var social: SocialSession
    @EnvironmentObject private var challenges: ChallengeStore
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var notifier = ChallengeNotifier.shared
    @StateObject private var sync = SyncService()
    @StateObject private var router = TabRouter()
    @Query private var rounds: [StoredRound]

    var body: some View {
        TabView(selection: router.selection) {
            HomeView(sync: sync)
                .appTab(.home, router: router)
                .tabItem { Label("Home", systemImage: "house.fill") }
            RoundsView(sync: sync)
                .appTab(.rounds, router: router)
                .tabItem { Label("Rounds", systemImage: "flag.fill") }
            PracticeTab()
                .appTab(.practice, router: router)
                .tabItem { Label("Practice", systemImage: "figure.golf") }
            ProgressTab()
                .appTab(.progress, router: router)
                .tabItem { Label("Progress", systemImage: "chart.line.uptrend.xyaxis") }
            SocialTab()
                .appTab(.feed, router: router)
                .tabItem { Label("Feed", systemImage: "person.2.fill") }
        }
        .tint(Theme.pine)
        .sheet(isPresented: $router.addingGolf) {
            AddGolfSheet(sync: sync) { router.select(.home) }.themed()
        }
        .sheet(isPresented: $router.addingRound) {
            AddRoundView(sync: sync).themed()
        }
        .sheet(isPresented: $router.importingFiles) {
            ImportView(sync: sync).themed()
        }
        .environmentObject(router)
        // Every page can pull to refresh and open Settings with the one sync.
        .environmentObject(sync)
        // Auto-share runs after each sync, and once the feed account loads.
        // Sample data is never auto-shared.
        .onChange(of: sync.lastSynced) {
            refreshChallenges()
            guard !session.isDemo else { return }
            Task { await social.autoShare(context: context) }
        }
        .onChange(of: social.profile?.id) {
            refreshChallenges()
            guard !session.isDemo else { return }
            Task { await social.autoShare(context: context) }
        }
        // Friends play while the app is away.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshChallenges() }
        }
        // A tapped notification opens its challenge, wherever you were.
        .sheet(item: $notifier.opened) { route in
            NavigationStack {
                ChallengeDetailView(id: route.id)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Done") { notifier.opened = nil } }
                    }
            }
            .themed()
            .task { await challenges.refresh(social: social, context: context, isDemo: session.isDemo) }
        }
        .task {
            refreshChallenges()
            let stale = sync.lastSynced.map { Date().timeIntervalSince($0) > 15 * 60 } ?? true
            // Sample data has to replace whatever else is on the phone.
            let needsSamples = session.isDemo && !rounds.contains { $0.id.hasPrefix(DemoData.idPrefix) }
            if stale || rounds.isEmpty || needsSamples {
                await sync.sync(session: session, context: context)
            }
        }
    }

    private func refreshChallenges() {
        Task { await challenges.refresh(social: social, context: context, isDemo: session.isDemo) }
    }
}
