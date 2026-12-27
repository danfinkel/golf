import Foundation

/// Values from Config/Social.xcconfig, passed through Info.plist.
enum SocialConfig {
    private static func string(_ key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : trimmed
    }

    static var supabaseURL: URL? { string("SupabaseURL").flatMap(URL.init(string:)) }
    static var supabaseKey: String? { string("SupabasePublishableKey") }

    /// The iOS OAuth client id; nil until Google sign-in is set up.
    static var googleClientID: String? {
        guard let id = string("GIDClientID"), id.hasSuffix(".apps.googleusercontent.com") else { return nil }
        return id
    }

    static var appleSignInEnabled: Bool { string("SignInWithAppleEnabled")?.uppercased() == "YES" }

    /// Email and password sign-in, the only Feed sign-in that works until
    /// Google or Apple is set up. Debug builds always show it; other builds
    /// (TestFlight, App Store) follow EMAIL_SIGN_IN_ENABLED.
    static var emailPasswordEnabled: Bool {
        #if DEBUG
        return true
        #else
        return string("EmailSignInEnabled")?.uppercased() == "YES"
        #endif
    }

    /// The Gemini coach and course overviews; off unless GEMINI_ENABLED is YES.
    static var geminiEnabled: Bool { string("GeminiEnabled")?.uppercased() == "YES" }

    /// Apple's cloud model for the coach. YES only in builds signed with the
    /// Private Cloud Compute entitlement: without it the app would crash.
    static var appleCloudCoachEnabled: Bool { string("AppleCloudCoachEnabled")?.uppercased() == "YES" }

    static var isConfigured: Bool { supabaseURL != nil && supabaseKey != nil }
}
