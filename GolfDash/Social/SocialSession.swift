import AuthenticationServices
import CryptoKit
import Foundation
import GoogleSignIn
import Supabase
import SwiftUI
import UIKit

/// Sign-in to the social feed (Supabase), separate from the TrackMan sign-in.
/// The dashboards work without it.
@MainActor
final class SocialSession: ObservableObject {
    enum State: Equatable {
        /// Config/Social.xcconfig has no Supabase project.
        case unavailable
        case loading
        case signedOut
        /// Signed in, but no username yet.
        case needsProfile(email: String?)
        case ready(SocialProfile)
    }

    @Published private(set) var state: State = .loading
    @Published var errorMessage: String?
    /// Goes up whenever you follow, unfollow, approve or remove someone, so
    /// the feed knows to reload.
    @Published var followsVersion = 0

    let client: SupabaseClient?
    private var authTask: Task<Void, Never>?
    /// The raw nonce for an in-flight Sign in with Apple request.
    private var appleNonce: String?
    /// True from checking a reset code until the new password is saved. The
    /// code alone signs you in, so `apply` waits rather than opening the feed
    /// on a password that hasn't changed yet.
    private var isResettingPassword = false
    /// The email whose reset code was accepted. A code works once, so trying
    /// another password after that skips the check.
    private var resetVerifiedEmail: String?

    init() {
        #if DEBUG
        if SampleFeed.isOn {
            client = nil
            state = SampleFeed.startsSignedOut ? .signedOut : .ready(SampleFeed.profile)
            return
        }
        #endif
        if let url = SocialConfig.supabaseURL, let key = SocialConfig.supabaseKey {
            client = SupabaseClient(supabaseURL: url, supabaseKey: key)
        } else {
            client = nil
            state = .unavailable
        }
        if let id = SocialConfig.googleClientID {
            GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: id)
        }
    }

    var profile: SocialProfile? {
        if case .ready(let profile) = state { return profile }
        return nil
    }

    /// Follows Supabase's auth state for the life of the app.
    func start() {
        guard let client, authTask == nil else { return }
        authTask = Task { [weak self] in
            for await change in client.auth.authStateChanges {
                guard let self else { return }
                await self.apply(change.session)
            }
        }
    }

    private func apply(_ session: Session?) async {
        guard !isResettingPassword else { return }
        guard let session, !session.isExpired else {
            state = .signedOut
            return
        }
        await loadProfile(for: session.user)
    }

    /// Reads your profile again, e.g. after changing settings.
    func reloadProfile() async {
        guard let client, let user = try? await client.auth.session.user else { return }
        await loadProfile(for: user)
    }

    private func loadProfile(for user: User) async {
        guard let client else { return }
        do {
            let rows: [SocialProfile] = try await client.from("profiles")
                .select()
                .eq("id", value: user.id.uuidString.lowercased())
                .limit(1)
                .execute()
                .value
            if let profile = rows.first {
                state = .ready(profile)
            } else {
                state = .needsProfile(email: user.email)
            }
        } catch {
            errorMessage = Self.describe(error)
            state = .needsProfile(email: user.email)
        }
    }

    // MARK: Google

    func signInWithGoogle() async {
        guard let client else { return }
        errorMessage = nil
        guard let presenter = Self.topViewController() else { return }
        do {
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter)
            guard let idToken = result.user.idToken?.tokenString else {
                errorMessage = "Google didn't return an identity token. Try again."
                return
            }
            try await client.auth.signInWithIdToken(credentials: .init(
                provider: .google,
                idToken: idToken,
                accessToken: result.user.accessToken.tokenString))
        } catch let error as GIDSignInError where error.code == .canceled {
            return
        } catch {
            errorMessage = Self.describe(error)
        }
    }

    func handle(url: URL) {
        GIDSignIn.sharedInstance.handle(url)
    }

    // MARK: Apple

    /// Prepares the Sign in with Apple request with a hashed nonce.
    func prepare(_ request: ASAuthorizationAppleIDRequest) {
        let nonce = Self.randomNonce()
        appleNonce = nonce
        request.requestedScopes = [.fullName, .email]
        request.nonce = Self.sha256(nonce)
    }

    func completeAppleSignIn(_ result: Result<ASAuthorization, Error>) async {
        guard let client else { return }
        errorMessage = nil
        switch result {
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code != .canceled { errorMessage = Self.describe(error) }
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8),
                  let nonce = appleNonce else {
                errorMessage = "Apple didn't return an identity token. Try again."
                return
            }
            do {
                try await client.auth.signInWithIdToken(credentials: .init(provider: .apple, idToken: idToken, nonce: nonce))
            } catch {
                errorMessage = Self.describe(error)
            }
        }
    }

    // MARK: Email and password

    /// Signs in, or creates the account first when `create` is true. Needs
    /// "Confirm email" turned off in Supabase while there is no custom SMTP.
    func signInWithPassword(email rawEmail: String, password: String, create: Bool) async {
        guard let client else { return }
        errorMessage = nil
        let email = rawEmail.trimmingCharacters(in: .whitespaces)
        do {
            if create {
                let response = try await client.auth.signUp(email: email, password: password)
                if response.session == nil {
                    errorMessage = "Account created. Open the confirmation email we sent, then come back and tap Sign in."
                }
            } else {
                _ = try await client.auth.signIn(email: email, password: password)
            }
        } catch {
            errorMessage = Self.describePasswordError(error, creating: create)
        }
    }

    /// Supabase's messages assume you know which of the two you meant. A new
    /// golfer who taps Sign in gets "Invalid login credentials", so point
    /// them at the other choice.
    private static func describePasswordError(_ error: Error, creating: Bool) -> String {
        let text = (describe(error) + " " + String(describing: error)).lowercased()
        if !creating && text.contains("invalid login credentials") {
            return "That email and password don't match a Feed account. New here? Choose Create account."
        }
        if creating && (text.contains("already registered") || text.contains("user_already_exists")) {
            return "That email already has a Feed account. Choose Sign in instead."
        }
        if text.contains("weak_password") || text.contains("password should be") {
            return "Pick a longer password: at least 8 characters."
        }
        return describe(error)
    }

    // MARK: Forgotten password

    struct PasswordResetError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Emails a code for choosing a new password. Supabase doesn't say when
    /// no account has that email, so neither can we. Needs custom SMTP and the
    /// code in the email template: see supabase/README.md.
    func sendPasswordResetCode(to email: String) async throws {
        #if DEBUG
        if SampleFeed.isOn { return }
        #endif
        guard let client else { return }
        do {
            try await client.auth.resetPasswordForEmail(email)
        } catch let error as AuthError where [.emailAddressNotAuthorized, .unexpectedFailure].contains(error.errorCode) {
            // Email isn't set up on the server, or its email service refused.
            throw PasswordResetError(message: "We couldn't send the email. Write to \(AppLinks.supportEmail) and we'll help.")
        } catch {
            throw Self.passwordResetError(error)
        }
    }

    /// Checks the emailed code, saves the new password and opens the feed.
    /// Supabase signs the account out everywhere else.
    func resetPassword(email: String, code: String, newPassword: String) async throws {
        #if DEBUG
        if SampleFeed.isOn {
            guard code == SampleFeed.resetCode else { throw Self.wrongResetCode }
            state = .ready(SampleFeed.profile)
            return
        }
        #endif
        guard let client else { return }
        isResettingPassword = true
        do {
            if resetVerifiedEmail != email {
                try await client.auth.verifyOTP(email: email, token: code, type: .recovery)
                resetVerifiedEmail = email
            }
            do {
                _ = try await client.auth.update(user: UserAttributes(password: newPassword))
            } catch let error as AuthError where error.errorCode == .samePassword {
                // They typed the password they'd forgotten. It works, so carry on.
            }
            let session = try await client.auth.session
            isResettingPassword = false
            resetVerifiedEmail = nil
            errorMessage = nil
            await apply(session)
        } catch {
            // Still signed out unless the code was accepted; then the next
            // try, or cancelPasswordReset, finishes it.
            if resetVerifiedEmail == nil { isResettingPassword = false }
            throw Self.passwordResetError(error)
        }
    }

    /// Leaving after the code was accepted but before a password was saved:
    /// drop the sign-in the code made, on this phone only.
    func cancelPasswordReset() async {
        guard resetVerifiedEmail != nil else { return }
        try? await client?.auth.signOut(scope: .local)
        resetVerifiedEmail = nil
        isResettingPassword = false
        state = .signedOut
    }

    private static let wrongResetCode = PasswordResetError(
        message: "That code is wrong or has expired. Check the newest email, or send another code.")

    private static func passwordResetError(_ error: Error) -> PasswordResetError {
        guard let auth = error as? AuthError else { return PasswordResetError(message: describe(error)) }
        switch auth.errorCode {
        case .otpExpired:
            return wrongResetCode
        case .weakPassword:
            return PasswordResetError(message: "Pick a stronger password: at least 8 characters, and not a common one.")
        case .overEmailSendRateLimit, .overRequestRateLimit:
            return PasswordResetError(message: "Too many tries just now. Wait a few minutes, then try again.")
        default:
            return PasswordResetError(message: describe(error))
        }
    }

    // MARK: Profile

    /// Creates the profile row. Returns false and sets errorMessage when the
    /// username is taken or invalid.
    func createProfile(username raw: String, displayName rawName: String) async -> Bool {
        guard let client else { return false }
        errorMessage = nil
        let username = Username.normalized(raw)
        let displayName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Username.isValid(username) else {
            errorMessage = "Usernames are 3 to 20 lowercase letters, numbers or underscores."
            return false
        }
        guard !displayName.isEmpty, displayName.count <= 50 else {
            errorMessage = "Add a display name of up to 50 characters."
            return false
        }
        do {
            let user = try await client.auth.session.user
            try await client.from("profiles")
                .insert(NewProfile(id: user.id, username: username, displayName: displayName))
                .execute()
            await loadProfile(for: user)
            return true
        } catch {
            let text = String(describing: error)
            errorMessage = text.contains("23505") || text.localizedCaseInsensitiveContains("duplicate")
                ? "@\(username) is taken. Try another."
                : Self.describe(error)
            return false
        }
    }

    /// Whether a username is free, for the hint under the field. The insert
    /// still has the final say. Nil when it couldn't check.
    func isUsernameAvailable(_ raw: String) async -> Bool? {
        guard let client else { return nil }
        let username = Username.normalized(raw)
        guard Username.isValid(username) else { return nil }
        struct Row: Decodable { let id: UUID }
        do {
            let rows: [Row] = try await client.from("profiles")
                .select("id")
                .eq("username", value: username)
                .limit(1)
                .execute()
                .value
            return rows.isEmpty
        } catch {
            return nil
        }
    }

    func signOut() async {
        await ChallengeNotifier.shared.signOut(self)
        GIDSignIn.sharedInstance.signOut()
        try? await client?.auth.signOut()
        state = client == nil ? .unavailable : .signedOut
    }

    // MARK: Helpers

    private static func describe(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        var top = scene?.keyWindow?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }

    private static func randomNonce(length: Int = 32) -> String {
        let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var generator = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in charset.randomElement(using: &generator)! })
    }

    private static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
