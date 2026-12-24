import Foundation
import Supabase
import TrackManKit

/// A golfer as search results and follow lists show them.
struct GolferSummary: Decodable, Identifiable, Hashable, Sendable {
    let id: UUID
    let username: String
    let displayName: String

    enum CodingKeys: String, CodingKey {
        case id, username
        case displayName = "display_name"
    }
}

struct GolferStats: Decodable, Equatable, Sendable {
    let followers: Int
    let following: Int
    let posts: Int
}

/// Cleans and ranks golfer searches.
enum GolferSearch {
    /// Three characters, so a search can't page through everyone on the app.
    static let minimumLength = 3

    /// Lowercase letters, digits and underscores, with any run of other
    /// characters turned into one space. That keeps the text safe to quote
    /// inside a PostgREST filter, which treats , . : ( ) " specially.
    static func cleaned(_ text: String) -> String {
        let kept = text.lowercased().map { ch -> Character in
            ch.isLetter || ch.isNumber || ch == "_" ? ch : " "
        }
        return String(kept).split(separator: " ").joined(separator: " ")
    }

    /// Exact username, then username starts with, then a word of the name
    /// starts with, then anything that contains it.
    static func ranked(_ golfers: [GolferSummary], for query: String) -> [GolferSummary] {
        let compact = query.replacingOccurrences(of: " ", with: "")
        func rank(_ golfer: GolferSummary) -> Int {
            let name = cleaned(golfer.displayName)
            if golfer.username == compact { return 0 }
            if golfer.username.hasPrefix(compact) { return 1 }
            if name.hasPrefix(query) || name.split(separator: " ").contains(where: { $0.hasPrefix(query) }) { return 2 }
            return 3
        }
        return golfers
            .map { ($0, rank($0)) }
            .sorted { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0.username < $1.0.username }
            .map(\.0)
    }
}

/// Where you stand with another golfer.
enum FollowState: Equatable, Sendable {
    case none, requested, following
}

/// Follows, requests, blocks, reports, settings and account deletion.
extension SocialSession {
    private func me() throws -> (SupabaseClient, UUID) {
        guard let client, let profile else { throw SocialError.notSignedIn }
        return (client, profile.id)
    }

    private func rows<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        try PostSummaries.decoder().decode(type, from: data)
    }

    private static func key(_ id: UUID) -> String { id.uuidString.lowercased() }

    // MARK: Search and profiles

    /// Golfers whose username or display name contains the text, excluding
    /// you, best matches first: "dan", "finkel" and "Dan Finkel" all find
    /// @danfinkel.
    func searchGolfers(_ text: String) async throws -> [GolferSummary] {
        let (client, myID) = try me()
        let query = GolferSearch.cleaned(text)
        guard query.count >= GolferSearch.minimumLength else { return [] }
        // Usernames have no spaces, so "dan finkel" looks for "danfinkel".
        // Values are quoted; cleaning left only letters, digits, _ and spaces.
        let username = query.replacingOccurrences(of: " ", with: "")
        let response = try await client.from("profiles")
            .select("id, username, display_name")
            .or("username.ilike.\"*\(username)*\",display_name.ilike.\"*\(query)*\"")
            .neq("id", value: Self.key(myID))
            .order("username", ascending: true)
            .limit(20)
            .execute()
        let golfers = try rows([GolferSummary].self, response.data)
        return GolferSearch.ranked(golfers, for: query)
    }

    func stats(for id: UUID) async throws -> GolferStats? {
        let (client, _) = try me()
        struct Params: Encodable {
            let userID: String
            enum CodingKeys: String, CodingKey { case userID = "user_id" }
        }
        let response = try await client.rpc("profile_stats", params: Params(userID: Self.key(id))).execute()
        return try rows([GolferStats].self, response.data).first
    }

    // MARK: Following

    private struct FollowRow: Decodable { let status: String }

    func followState(with id: UUID) async throws -> FollowState {
        let (client, myID) = try me()
        let response = try await client.from("follows")
            .select("status")
            .eq("follower_id", value: Self.key(myID))
            .eq("followee_id", value: Self.key(id))
            .execute()
        switch try rows([FollowRow].self, response.data).first?.status {
        case "accepted": return .following
        case "pending": return .requested
        default: return .none
        }
    }

    /// Follows, or asks to when they approve followers. Returns the new state.
    func follow(_ id: UUID) async throws -> FollowState {
        let (client, _) = try me()
        struct NewFollow: Encodable {
            let followeeID: String
            enum CodingKeys: String, CodingKey { case followeeID = "followee_id" }
        }
        try await client.from("follows").insert(NewFollow(followeeID: Self.key(id))).execute()
        followsVersion += 1
        return try await followState(with: id)
    }

    /// Unfollows, or withdraws a request.
    func unfollow(_ id: UUID) async throws {
        let (client, myID) = try me()
        try await client.from("follows").delete()
            .eq("follower_id", value: Self.key(myID))
            .eq("followee_id", value: Self.key(id))
            .execute()
        followsVersion += 1
    }

    /// Whether they follow you (approved), for a Follow back button.
    func followsMe(_ id: UUID) async throws -> Bool {
        let (client, myID) = try me()
        let response = try await client.from("follows")
            .select("status")
            .eq("follower_id", value: Self.key(id))
            .eq("followee_id", value: Self.key(myID))
            .eq("status", value: "accepted")
            .execute()
        return !(try rows([FollowRow].self, response.data)).isEmpty
    }

    private struct RequestRow: Decodable {
        let follower: GolferSummary?
    }

    /// People waiting for you to approve them.
    func followRequests() async throws -> [GolferSummary] {
        let (client, myID) = try me()
        let response = try await client.from("follows")
            .select("follower:profiles!follows_follower_id_fkey(id, username, display_name)")
            .eq("followee_id", value: Self.key(myID))
            .eq("status", value: "pending")
            .order("created_at", ascending: false)
            .execute()
        return try rows([RequestRow].self, response.data).compactMap(\.follower)
    }

    func approve(_ followerID: UUID) async throws {
        let (client, myID) = try me()
        try await client.from("follows")
            .update(["status": "accepted"])
            .eq("follower_id", value: Self.key(followerID))
            .eq("followee_id", value: Self.key(myID))
            .execute()
        followsVersion += 1
    }

    /// Declines a request, or removes an existing follower.
    func removeFollower(_ followerID: UUID) async throws {
        let (client, myID) = try me()
        try await client.from("follows").delete()
            .eq("follower_id", value: Self.key(followerID))
            .eq("followee_id", value: Self.key(myID))
            .execute()
        followsVersion += 1
    }

    // MARK: Blocking and reporting

    func block(_ id: UUID) async throws {
        let (client, _) = try me()
        struct NewBlock: Encodable {
            let blockedID: String
            enum CodingKeys: String, CodingKey { case blockedID = "blocked_id" }
        }
        try await client.from("blocks")
            .upsert(NewBlock(blockedID: Self.key(id)), onConflict: "blocker_id,blocked_id", ignoreDuplicates: true)
            .execute()
        followsVersion += 1
    }

    func unblock(_ id: UUID) async throws {
        let (client, myID) = try me()
        try await client.from("blocks").delete()
            .eq("blocker_id", value: Self.key(myID))
            .eq("blocked_id", value: Self.key(id))
            .execute()
    }

    private struct BlockRow: Decodable {
        let blocked: GolferSummary?
    }

    /// People you blocked, so you can unblock them.
    func blockedGolfers() async throws -> [GolferSummary] {
        let (client, myID) = try me()
        let response = try await client.from("blocks")
            .select("blocked:profiles!blocks_blocked_id_fkey(id, username, display_name)")
            .eq("blocker_id", value: Self.key(myID))
            .execute()
        return try rows([BlockRow].self, response.data).compactMap(\.blocked)
    }

    enum ReportTarget {
        case post(UUID), comment(UUID), golfer(UUID)
    }

    func report(_ target: ReportTarget, reason: String) async throws {
        let (client, _) = try me()
        struct NewReport: Encodable {
            var postID: String?
            var commentID: String?
            var profileID: String?
            let reason: String
            enum CodingKeys: String, CodingKey {
                case reason
                case postID = "post_id"
                case commentID = "comment_id"
                case profileID = "profile_id"
            }
        }
        var row = NewReport(reason: String(reason.prefix(500)))
        switch target {
        case .post(let id): row.postID = Self.key(id)
        case .comment(let id): row.commentID = Self.key(id)
        case .golfer(let id): row.profileID = Self.key(id)
        }
        try await client.from("reports").insert(row).execute()
    }

    // MARK: Settings and account

    func updatePrivacy(approveFollowers: Bool, defaultVisibility: PostVisibility) async throws {
        let (client, myID) = try me()
        struct Changes: Encodable {
            let approveFollowers: Bool
            let defaultVisibility: PostVisibility
            enum CodingKeys: String, CodingKey {
                case approveFollowers = "approve_followers"
                case defaultVisibility = "default_visibility"
            }
        }
        try await client.from("profiles")
            .update(Changes(approveFollowers: approveFollowers, defaultVisibility: defaultVisibility))
            .eq("id", value: Self.key(myID))
            .execute()
        await reloadProfile()
    }

    /// Deletes the account and everything it posted, then signs out.
    func deleteAccount() async throws {
        // Works before a username is picked, too.
        guard let client else { throw SocialError.notSignedIn }
        try await client.rpc("delete_my_account").execute()
        await signOut()
    }
}
