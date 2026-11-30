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

    /// Email and password sign-in is a developer convenience until Google
    /// and Apple are set up; release builds never show it.
    static var emailPasswordEnabled: Bool {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }

    static var isConfigured: Bool { supabaseURL != nil && supabaseKey != nil }
}
