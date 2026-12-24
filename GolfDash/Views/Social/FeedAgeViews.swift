import SwiftUI
import TrackManKit

/// Whether this phone's golfer is old enough for the Feed. Asked once,
/// before anything that could collect personal information. The birthday
/// itself is never saved or sent: only "old enough", or the day to ask again.
enum FeedAgeStore {
    static let confirmedKey = "feedAgeConfirmed"
    /// Seconds since 1970; zero when nobody has been turned away.
    static let blockedUntilKey = "feedAgeBlockedUntil"

    /// What the App Store's age range said, where the law has us ask for it
    /// (see AppAgeCheck). Old enough here skips the typed birthday.
    static let appStoreKey = "feedAgeAppStore"
    enum AppStoreAnswer: Int { case unknown, oldEnough, tooYoung }

    static func save(oldEnough: Bool) {
        let answer: AppStoreAnswer = oldEnough ? .oldEnough : .tooYoung
        UserDefaults.standard.set(answer.rawValue, forKey: appStoreKey)
    }

    static var isBlocked: Bool {
        UserDefaults.standard.integer(forKey: appStoreKey) == AppStoreAnswer.tooYoung.rawValue
            || UserDefaults.standard.double(forKey: blockedUntilKey) > Date().timeIntervalSince1970
    }

    /// The acceptance tests start with nothing answered.
    static func resetIfTesting() {
        guard UserDefaults.standard.bool(forKey: "resetFeedAge") else { return }
        UserDefaults.standard.removeObject(forKey: confirmedKey)
        UserDefaults.standard.removeObject(forKey: blockedUntilKey)
        UserDefaults.standard.removeObject(forKey: appStoreKey)
    }
}

/// Shows its content only to golfers old enough for the Feed.
struct FeedAgeGate<Content: View>: View {
    @AppStorage(FeedAgeStore.confirmedKey) private var confirmed = false
    @AppStorage(FeedAgeStore.blockedUntilKey) private var blockedUntil = 0.0
    @AppStorage(FeedAgeStore.appStoreKey) private var appStore = FeedAgeStore.AppStoreAnswer.unknown
    @ViewBuilder let content: () -> Content

    // Too young by either answer keeps the Feed closed; old enough by the
    // App Store's answer skips the question.
    var body: some View {
        if appStore == .tooYoung || blockedUntil > Date().timeIntervalSince1970 {
            FeedAgeBlockedView()
        } else if appStore == .oldEnough || confirmed {
            content()
        } else {
            FeedAgeQuestionView { allowedFrom in
                if allowedFrom <= .now {
                    confirmed = true
                } else {
                    // Remembered, so going back and trying another year doesn't work.
                    blockedUntil = allowedFrom.timeIntervalSince1970
                }
            }
        }
    }
}

/// Asks for a birth month and year. It doesn't say what the answer is for:
/// the FTC's guidance is that hinting at the minimum age invites a made-up one.
private struct FeedAgeQuestionView: View {
    let onAnswer: (Date) -> Void
    @State private var month = ""
    @State private var year = ""
    @State private var invalid = false

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: "calendar")
                    .font(.system(size: 44))
                    .foregroundStyle(Theme.pine)
                    .padding(.top, 32)
                Text("When were you born?")
                    .font(Theme.display(.title2))
                    .foregroundStyle(Theme.ink)
                Text("We ask before you use the Feed. Your birthday isn't saved or sent anywhere.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    field("Month (1 to 12)", text: $month, digits: 2)
                    field("Year (4 digits)", text: $year, digits: 4)
                }
                if invalid {
                    Text("Check the month and year.").font(.footnote).foregroundStyle(.red)
                }
                Button {
                    if let month = Int(month), let year = Int(year),
                       let allowedFrom = FeedAge.allowedFrom(month: month, year: year) {
                        onAnswer(allowedFrom)
                    } else {
                        invalid = true
                    }
                } label: {
                    Text("Continue").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(month.isEmpty || year.count < 4)
            }
            .padding(24)
        }
    }

    private func field(_ label: String, text: Binding<String>, digits: Int) -> some View {
        TextField(label, text: text)
            .keyboardType(.numberPad)
            .textFieldStyle(.roundedBorder)
            .accessibilityLabel(label)
            .onChange(of: text.wrappedValue) { _, new in
                invalid = false
                let kept = String(new.filter(\.isNumber).prefix(digits))
                if kept != new { text.wrappedValue = kept }
            }
    }
}

/// The Feed for someone too young for it. If an account was already made on
/// this phone, it can be deleted here.
private struct FeedAgeBlockedView: View {
    @EnvironmentObject private var social: SocialSession
    @State private var confirmDelete = false
    @State private var errorMessage: String?

    private var signedIn: Bool {
        switch social.state {
        case .ready, .needsProfile: return true
        default: return false
        }
    }

    var body: some View {
        VStack(spacing: 20) {
            ContentUnavailableView("The Feed isn't available to you yet",
                                   systemImage: "person.2.slash",
                                   description: Text("Everything else in the app works without it."))
            if signedIn {
                Button("Delete feed account", role: .destructive) { confirmDelete = true }
            }
            if let errorMessage {
                Text(errorMessage).font(.footnote).foregroundStyle(.red)
            }
        }
        .padding(24)
        .confirmationDialog("Delete your feed account?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete account", role: .destructive) {
                Task {
                    do { try await social.deleteAccount() } catch { errorMessage = error.localizedDescription }
                }
            }
        } message: {
            Text("This permanently deletes your profile, posts, kudos, comments and follows. It can't be undone.")
        }
    }
}
