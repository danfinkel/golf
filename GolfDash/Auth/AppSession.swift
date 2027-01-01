import Foundation
import SwiftUI
import TrackManKit
import WebKit

/// Where rounds and practice come from. The player picks at first launch
/// and can switch in Settings.
enum DataSource: String, CaseIterable, Identifiable {
    /// Signs in to TrackMan and downloads new rounds and sessions.
    case trackMan
    /// The player's own CSV files. No account, and nothing is downloaded.
    case files

    static let storageKey = "dataSource"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .trackMan: return "Sync with TrackMan"
        case .files: return "My own files"
        }
    }

    var detail: String {
        switch self {
        case .trackMan: return "Signs in and downloads new rounds and sessions"
        case .files: return "Import CSV files; no TrackMan account needed"
        }
    }
}

/// App-wide sign-in state plus the API client built on it.
@MainActor
final class AppSession: ObservableObject {
    enum State: Equatable { case loading, signedOut, signedIn }

    @Published private(set) var state: State = .loading
    @Published private(set) var displayName: String?
    /// True when TrackMan ended the session on its own (not a sign-out), so
    /// the welcome screen reopens the login sheet. The saved TrackMan login
    /// usually lets that sheet finish without the password.
    @Published private(set) var sessionEnded = false
    /// Demo mode: made-up sample data instead of a TrackMan account, for
    /// App Review and for anyone who wants to look around first.
    @Published private(set) var isDemo = UserDefaults.standard.bool(forKey: AppSession.demoKey)

    @Published private(set) var dataSource = UserDefaults.standard.string(forKey: DataSource.storageKey)
        .flatMap(DataSource.init(rawValue:)) ?? .trackMan

    /// Showing the player's own files, not TrackMan or sample data.
    var usesFiles: Bool { !isDemo && dataSource == .files }

    /// What to print under a handicap: where it came from.
    var handicapSource: String { isDemo ? "Sample handicap" : usesFiles ? "From your files" : "TrackMan handicap" }

    static let demoKey = "demoMode"
    static let demoName = "Sample golfer"

    let config: TrackManConfig
    let tokens: TokenProvider
    let api: TrackManAPI
    private let cookieStore: CookieStore

    init(
        config: TrackManConfig = .portal,
        store: TokenStore = KeychainTokenStore(),
        cookieStore: CookieStore = KeychainCookieStore()
    ) {
        self.config = config
        self.cookieStore = cookieStore
        let refresher = PortalSessionClient(
            config: config,
            cookies: { await AppSession.portalCookies(saved: cookieStore) },
            onCookies: { renewed in await AppSession.remember(renewed, in: cookieStore, config: config) }
        )
        self.tokens = TokenProvider(refresher: refresher, store: store)
        self.api = TrackManAPI(client: GraphQLClient(config: config, tokens: tokens))
    }

    /// The web view's cookies, plus any saved TrackMan cookies the web view
    /// lost (session cookies do not outlive the app).
    static func portalCookies(saved store: CookieStore) async -> [HTTPCookie] {
        let live = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        let liveStored = live.map(StoredCookie.init)
        let saved = (try? store.load()) ?? []
        return PortalCookies.merge(saved, with: liveStored).compactMap(\.cookie)
    }

    /// Saves cookies the portal set and puts them in the web view too.
    static func remember(_ cookies: [HTTPCookie], in store: CookieStore, config: TrackManConfig) async {
        let relevant = PortalCookies.relevant(cookies, domain: config.cookieDomain)
        guard !relevant.isEmpty else { return }
        let merged = PortalCookies.merge((try? store.load()) ?? [], with: relevant.map(StoredCookie.init))
        try? store.save(merged)
        let webStore = WKWebsiteDataStore.default().httpCookieStore
        for cookie in relevant {
            await webStore.setCookie(cookie)
        }
    }

    func restore() async {
        guard state == .loading else { return }
        if isDemo {
            displayName = Self.demoName
            state = .signedIn
            return
        }
        if usesFiles {
            state = .signedIn
            return
        }
        #if DEBUG
        // CI can't sign in to TrackMan, so the acceptance test opens the
        // first sync without an account (see `SyncService.sync`).
        if UserDefaults.standard.string(forKey: SyncService.sampleFirstSyncKey) != nil {
            state = .signedIn
            return
        }
        #endif
        await restoreSavedCookies()
        let current = await tokens.current
        apply(current)
    }

    /// Opens the app on sample data, with no TrackMan account.
    func startDemo() {
        isDemo = true
        UserDefaults.standard.set(true, forKey: Self.demoKey)
        sessionEnded = false
        displayName = Self.demoName
        state = .signedIn
    }

    /// Works from the player's own files from now on. A TrackMan sign-in is
    /// kept but not used, so switching back doesn't need the password.
    func useFiles() {
        endDemo()
        setSource(.files)
        sessionEnded = false
        displayName = nil
        state = .signedIn
    }

    /// Goes back to syncing. False when there's no saved TrackMan sign-in:
    /// show the login sheet, and `completeSignIn` makes the switch.
    func useTrackMan() async -> Bool {
        await restoreSavedCookies()
        guard let current = await tokens.current else { return false }
        setSource(.trackMan)
        apply(current)
        return true
    }

    /// Called by the login sheet once the portal has handed over a token.
    func completeSignIn(with newTokens: TokenSet) async throws {
        try await tokens.signIn(with: newTokens)
        await saveWebCookies()
        // Only now: a failed sign-in stays on the sample data.
        endDemo()
        setSource(.trackMan)
        sessionEnded = false
        apply(newTokens)
    }

    /// Forgets the token, the saved cookies and the web view's TrackMan
    /// data, so the next sign-in asks for credentials again.
    func signOut() async {
        endDemo()
        setSource(.trackMan)
        await tokens.signOut()
        try? cookieStore.clear()
        let store = WKWebsiteDataStore.default()
        let records = await store.dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes())
        let trackman = records.filter { $0.displayName.lowercased().contains("trackman") }
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: trackman)
        sessionEnded = false
        apply(nil)
    }

    /// Any call that finds the session ended routes back to sign-in. The
    /// TrackMan login cookies are kept, so signing back in is usually one
    /// tap with no password.
    func handle(_ error: Error) async {
        guard !isDemo, !usesFiles else { return }
        if let auth = error as? AuthError, auth == .reauthenticationRequired || auth == .notSignedIn {
            await tokens.signOut()
            sessionEnded = true
            apply(nil)
        }
    }

    /// Puts saved cookies back into the web view after a restart, where
    /// session cookies are gone.
    private func restoreSavedCookies() async {
        let saved = (try? cookieStore.load()) ?? []
        let cookies = PortalCookies.relevant(saved.compactMap(\.cookie), domain: config.cookieDomain)
        guard !cookies.isEmpty else { return }
        let webStore = WKWebsiteDataStore.default().httpCookieStore
        let live = Set(await webStore.allCookies().map { "\($0.name)|\($0.domain)|\($0.path)" })
        for cookie in cookies where !live.contains("\(cookie.name)|\(cookie.domain)|\(cookie.path)") {
            await webStore.setCookie(cookie)
        }
    }

    /// Snapshots TrackMan's cookies from the web view after a sign-in.
    private func saveWebCookies() async {
        let live = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        let relevant = PortalCookies.relevant(live, domain: config.cookieDomain)
        guard !relevant.isEmpty else { return }
        try? cookieStore.save(relevant.map(StoredCookie.init))
    }

    private func setSource(_ source: DataSource) {
        dataSource = source
        UserDefaults.standard.set(source.rawValue, forKey: DataSource.storageKey)
    }

    private func endDemo() {
        isDemo = false
        UserDefaults.standard.removeObject(forKey: Self.demoKey)
    }

    private func apply(_ tokens: TokenSet?) {
        displayName = tokens?.claims?.displayName
        state = tokens == nil ? .signedOut : .signedIn
    }
}
