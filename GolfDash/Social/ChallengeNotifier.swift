import TrackManKit
import UIKit
import UserNotifications

/// Compete's notifications, the only ones the app has: a friend dares you, a
/// friend has played against your round, and two days left to play yours.
/// The server sends the first two; the phone sets the last one itself.
@MainActor
final class ChallengeNotifier: NSObject, ObservableObject {
    static let shared = ChallengeNotifier()

    /// The challenge whose notification was tapped, until the app opens it.
    @Published var opened: ChallengeRoute?

    private weak var social: SocialSession?
    /// Apple's address for the app on this phone. Fresh at every launch.
    private var token: String?
    /// The token and golfer the server was last told about.
    private var saved: String?

    private static let deadlinePrefix = "challenge-deadline-"
    private static let notice: TimeInterval = 2 * 86_400

    #if DEBUG
    private static let isSandbox = true
    #else
    private static let isSandbox = false
    #endif

    private static var isOff: Bool {
        #if DEBUG
        return SampleFeed.isOn
        #else
        return false
        #endif
    }

    // MARK: Permission

    /// Asked once, right after the golfer first sends or takes on a
    /// challenge, when it's clear what the notifications are for.
    func askPermission() {
        guard !Self.isOff else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            guard await center.notificationSettings().authorizationStatus == .notDetermined,
                  (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            UIApplication.shared.registerForRemoteNotifications()
        }
    }

    // MARK: Keeping up

    /// Call with the latest challenges: tells the server where this phone is
    /// and sets the two-day reminders.
    func update(_ challenges: [Challenge], me: UUID, social: SocialSession) async {
        guard !Self.isOff else { return }
        self.social = social
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }
        if token == nil {
            UIApplication.shared.registerForRemoteNotifications()
        } else {
            await saveToken()
        }

        await removeDeadlines()
        for challenge in challenges {
            guard challenge.targetID != me, let mine = challenge.player(me), mine.status == .accepted, mine.entry == nil,
                  let target = challenge.target else { continue }
            let wait = challenge.endsAt.timeIntervalSinceNow - Self.notice
            guard wait > 60 else { continue }
            let content = UNMutableNotificationContent()
            content.title = "2 days left to beat \(target.firstName)"
            content.body = "\(challenge.placeLabel). Your next round there counts."
            if challenge.course == nil { content.body = "\(challenge.placeLabel). Your next round counts." }
            content.sound = .default
            content.userInfo = ["challenge": challenge.id.uuidString]
            try? await center.add(UNNotificationRequest(
                identifier: Self.deadlinePrefix + challenge.id.uuidString, content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)))
        }
    }

    func registered(_ data: Data) {
        token = data.map { String(format: "%02x", $0) }.joined()
        Task { await saveToken() }
    }

    private func saveToken() async {
        guard let token, let social, let me = social.profile?.id else { return }
        let key = "\(token)|\(me)"
        guard saved != key else { return }
        do {
            try await social.savePushToken(token, sandbox: Self.isSandbox)
            saved = key
        } catch {
            // Tried again at the next refresh.
        }
    }

    /// Call before signing out of the feed, while the server still knows who's asking.
    func signOut(_ social: SocialSession) async {
        guard !Self.isOff else { return }
        // Stops them on this phone even if the server can't be reached.
        UIApplication.shared.unregisterForRemoteNotifications()
        if let token { try? await social.removePushToken(token) }
        token = nil
        saved = nil
        await removeDeadlines()
    }

    private func removeDeadlines() async {
        let center = UNUserNotificationCenter.current()
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.deadlinePrefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)
    }
}

extension ChallengeNotifier: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let text = response.notification.request.content.userInfo["challenge"] as? String
        if let id = text.flatMap(UUID.init(uuidString:)) {
            Task { @MainActor in self.opened = ChallengeRoute(id: id) }
        }
        completionHandler()
    }
}

/// SwiftUI has no way of its own to receive the push token.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Set before launch ends, or a tap that opened the app is lost.
        UNUserNotificationCenter.current().delegate = ChallengeNotifier.shared
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        ChallengeNotifier.shared.registered(deviceToken)
    }
}
