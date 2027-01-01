import SwiftUI

/// The five tabs of the signed-in app.
enum AppTab: Hashable, CaseIterable {
    case home, rounds, practice, progress, feed
}

/// Which tab is showing, and the standard tab bar behaviour SwiftUI leaves
/// out on iOS 17: each tab keeps its place when you switch away and back,
/// and tapping the tab you're already on goes back to its first page.
///
/// SwiftUI keeps every tab's navigation alive by itself, so the first part
/// is free. For the second, each tab's root page reports when it's on
/// screen (`tabRoot()`), and re-selecting a tab whose root is covered
/// rebuilds that tab's navigation stack from its root.
final class TabRouter: ObservableObject {
    @Published private(set) var selected: AppTab = .home
    /// Bumped to send a tab back to its root; used as the tab's view identity.
    @Published private(set) var resets: [AppTab: Int] = [:]
    /// The "Add your golf", "Import files" and "Add a round" sheets. `MainTabView` shows
    /// them, so they outlive the card that asked: importing makes that card
    /// go away.
    @Published var addingGolf = false
    @Published var importingFiles = false
    @Published var addingRound = false
    /// Tabs whose root page is on screen. Plain storage: changes here
    /// shouldn't redraw anything.
    private var atRoot: Set<AppTab> = []

    /// The TabView's selection. SwiftUI calls the setter on every tap of a
    /// tab, including the one already showing.
    var selection: Binding<AppTab> {
        Binding(get: { self.selected }, set: { self.select($0) })
    }

    func select(_ tab: AppTab) {
        if tab == selected {
            popToRoot(tab)
        } else {
            selected = tab
        }
    }

    func popToRoot(_ tab: AppTab) {
        guard !atRoot.contains(tab) else { return }
        resets[tab, default: 0] += 1
    }

    /// Opens "Add your golf" from sample data. Every tab goes back to its
    /// first page, because the samples on the deeper ones are about to go.
    func addGolf() {
        closePages()
        addingGolf = true
    }

    /// Every tab back to its first page, before something they may be
    /// showing is deleted.
    func closePages() {
        AppTab.allCases.forEach(popToRoot)
    }

    func identity(of tab: AppTab) -> Int { resets[tab, default: 0] }

    fileprivate func root(of tab: AppTab, isVisible: Bool) {
        if isVisible { atRoot.insert(tab) } else { atRoot.remove(tab) }
    }
}

private struct AppTabKey: EnvironmentKey {
    static let defaultValue: AppTab? = nil
}

extension EnvironmentValues {
    /// The tab a view lives in, if any.
    var appTab: AppTab? {
        get { self[AppTabKey.self] }
        set { self[AppTabKey.self] = newValue }
    }
}

private struct TabRootTracker: ViewModifier {
    @Environment(\.appTab) private var tab
    @EnvironmentObject private var router: TabRouter

    func body(content: Content) -> some View {
        content
            .onAppear { if let tab { router.root(of: tab, isVisible: true) } }
            .onDisappear { if let tab { router.root(of: tab, isVisible: false) } }
    }
}

extension View {
    /// Marks the first page of a tab, so tapping the tab again only resets
    /// it when you've gone deeper.
    func tabRoot() -> some View {
        modifier(TabRootTracker())
    }

    /// Puts a tab's content in the tab bar, keyed so `TabRouter.popToRoot`
    /// can send it back to its first page.
    func appTab(_ tab: AppTab, router: TabRouter) -> some View {
        environment(\.appTab, tab)
            .id(router.identity(of: tab))
            .tag(tab)
    }
}
