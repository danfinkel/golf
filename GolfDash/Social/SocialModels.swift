import Foundation
import TrackManKit

/// A row of the `profiles` table.
struct SocialProfile: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    var username: String
    var displayName: String
    var avatarPath: String?
    var handicap: Double?
    var approveFollowers: Bool
    var defaultVisibility: PostVisibility

    enum CodingKeys: String, CodingKey {
        case id, username, handicap
        case displayName = "display_name"
        case avatarPath = "avatar_path"
        case approveFollowers = "approve_followers"
        case defaultVisibility = "default_visibility"
    }
}

/// The columns sent when creating a profile; the rest take database defaults.
struct NewProfile: Encodable, Sendable {
    let id: UUID
    let username: String
    let displayName: String

    enum CodingKeys: String, CodingKey {
        case id, username
        case displayName = "display_name"
    }
}

enum Username {
    /// Lowercase letters, digits and underscores, 3 to 20 long, matching
    /// the database check.
    static func normalized(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespaces).lowercased()
    }

    static func isValid(_ name: String) -> Bool {
        (3...20).contains(name.count) && name.allSatisfy { ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "_" }
            && name == name.lowercased()
    }

    /// A starting suggestion from a display name or email: "Dan Finkel" -> "danfinkel".
    static func suggestion(from text: String) -> String {
        let base = text.split(separator: "@").first.map(String.init) ?? text
        let cleaned = base.lowercased().filter { ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "_" }
        return String(cleaned.prefix(20))
    }
}
