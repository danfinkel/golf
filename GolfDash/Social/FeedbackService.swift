import Foundation
import Supabase
import UIKit

/// Sends the feedback form to Supabase (`send_feedback`). Works signed in or
/// out, and never says which Feed account it came from.
enum FeedbackService {
    enum Kind: String, CaseIterable, Identifiable {
        case bug, idea
        var id: Self { self }
        var title: String { self == .bug ? "Something's wrong" : "Idea" }
    }

    struct SendError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// The server's limit too.
    static let maxLength = 4000

    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    @MainActor static var iOSVersion: String { UIDevice.current.systemVersion }

    private struct Params: Encodable {
        let p_kind: String
        let p_message: String
        let p_source = "app"
        let p_email: String?
        let p_app_version: String
        let p_ios_version: String
    }

    @MainActor
    static func send(_ kind: Kind, message: String, email: String?, client: SupabaseClient?) async throws {
        #if DEBUG
        // The acceptance tests go through the form without sending anything.
        if UserDefaults.standard.bool(forKey: "sampleFeedback") { return }
        #endif
        let failed = SendError(message: "That didn't send. Check your connection and try again, or email \(AppLinks.supportEmail).")
        guard let client else { throw failed }
        do {
            try await client.rpc("send_feedback", params: Params(
                p_kind: kind.rawValue, p_message: message, p_email: email,
                p_app_version: appVersion, p_ios_version: iOSVersion)).execute()
        } catch let error as PostgrestError where ["DP002", "DP003"].contains(error.code) {
            throw SendError(message: error.message)
        } catch {
            throw failed
        }
    }
}
