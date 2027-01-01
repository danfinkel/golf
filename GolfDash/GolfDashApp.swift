import SwiftData
import SwiftUI

@main
struct GolfDashApp: App {
    @UIApplicationDelegateAdaptor private var appDelegate: AppDelegate
    @StateObject private var session = AppSession()
    @StateObject private var social = SocialSession()
    @StateObject private var challenges = ChallengeStore()
    private let container = LocalStore.makeContainer()

    init() {
        FeedAgeStore.resetIfTesting()
        // UIKit bars and controls take the theme's font before the first screen.
        ThemeChrome.apply(ThemeStore.shared.theme)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
                .environmentObject(social)
                .environmentObject(challenges)
                .themed()
                .onOpenURL { social.handle(url: $0) }
                .task { social.start() }
                .modifier(AppAgeCheck())
        }
        .modelContainer(container)
    }
}

struct RootView: View {
    @EnvironmentObject private var session: AppSession
    @State private var showSplash = true

    var body: some View {
        ZStack {
            Group {
                switch session.state {
                case .loading:
                    Theme.ground.ignoresSafeArea()
                case .signedOut:
                    WelcomeView()
                case .signedIn:
                    MainTabView()
                }
            }
            if showSplash {
                SplashView()
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        // The window exists by now: give it the theme's accent as its tint.
        .onAppear { ThemeChrome.apply(ThemeStore.shared.theme) }
        .task { await session.restore() }
        .task {
            // Show the splash for one second on every launch, while the
            // session restores underneath.
            try? await Task.sleep(for: .seconds(1))
            withAnimation(.easeOut(duration: 0.35)) { showSplash = false }
        }
    }
}

/// The launch screen: icon, wordmark and tagline on fairway green.
struct SplashView: View {
    var body: some View {
        ZStack {
            Theme.headerVertical
                .ignoresSafeArea()
            VStack(spacing: 18) {
                AppMark()
                    .frame(width: 112, height: 112)
                    .shadow(color: .black.opacity(0.3), radius: 14, y: 8)
                Text("D-Plane")
                    .font(Theme.display())
                    .foregroundStyle(.white)
                Text("Know where your strokes go.")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.flag)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
