import Foundation
import Supabase
import TrackManKit

/// Sharing, the feed, kudos and comments. Rows are decoded with
/// PostSummaries.decoder() from the raw response, so dates and the summary
/// JSON read the same way everywhere.
extension SocialSession {
    enum SocialError: LocalizedError {
        case notSignedIn
        case cannotShare

        var errorDescription: String? {
            switch self {
            case .notSignedIn: return "Sign in on the Feed tab first."
            case .cannotShare: return "Only finished rounds can be shared."
            }
        }
    }

    /// The server's filter refused the text (see the text_filter migration).
    /// Its message says so in plain words, ready to show.
    static func isRefusedText(_ error: Error) -> Bool {
        String(describing: error).contains("DP001")
    }

    private struct InsertedID: Decodable { let id: UUID }

    private func requireClient() throws -> (SupabaseClient, SocialProfile) {
        guard let client, let profile else { throw SocialError.notSignedIn }
        return (client, profile)
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try PostSummaries.decoder().decode(type, from: data)
    }

    // MARK: Sharing

    /// Shares (or re-shares) a finished round. Returns the post id.
    func share(round: RoundFacts, visibility: PostVisibility, caption: String?, includeHoles: Bool) async throws -> UUID {
        let (client, profile) = try requireClient()
        let options = SharingOptions(includeHandicap: false, includeHoles: includeHoles)
        guard let post = PostSummaries.roundPost(round, visibility: visibility, caption: caption,
                                                 options: options, ownerID: profile.id) else {
            throw SocialError.cannotShare
        }
        return try await upsert(post, client: client)
    }

    /// Shares (or re-shares) a practice session. Returns the post id.
    func share(sessionID: String, date: Date, kind: String?, shots: [ShotSample],
               visibility: PostVisibility, caption: String?) async throws -> UUID {
        let (client, profile) = try requireClient()
        let post = PostSummaries.practicePost(sessionID: sessionID, date: date, kind: kind, shots: shots,
                                              visibility: visibility, caption: caption, ownerID: profile.id)
        return try await upsert(post, client: client)
    }

    private func upsert<S: Codable & Sendable & Equatable>(_ post: NewPost<S>, client: SupabaseClient) async throws -> UUID {
        let response = try await client.from("posts")
            .upsert(post, onConflict: "owner_id,source,source_id")
            .select("id")
            .execute()
        guard let row = try decode([InsertedID].self, from: response.data).first else {
            throw SocialError.cannotShare
        }
        return row.id
    }

    func deletePost(_ id: UUID) async throws {
        let (client, _) = try requireClient()
        try await client.from("posts").delete().eq("id", value: id.uuidString.lowercased()).execute()
    }

    // MARK: Feed

    private struct FeedParams: Encodable {
        let beforePlayedAt: String?
        let beforeID: String?
        let pageSize: Int

        enum CodingKeys: String, CodingKey {
            case beforePlayedAt = "before_played_at"
            case beforeID = "before_id"
            case pageSize = "page_size"
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(beforePlayedAt, forKey: .beforePlayedAt)
            try c.encodeIfPresent(beforeID, forKey: .beforeID)
            try c.encode(pageSize, forKey: .pageSize)
        }
    }

    static let feedPageSize = 20

    /// A page of the feed, newest first. Pass the last item you have to get the next page.
    func feedPage(after last: FeedItem? = nil) async throws -> [FeedItem] {
        let (client, _) = try requireClient()
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let params = FeedParams(beforePlayedAt: last.map { formatter.string(from: $0.playedAt) },
                                beforeID: last?.id.uuidString.lowercased(),
                                pageSize: Self.feedPageSize)
        let response = try await client.rpc("get_feed", params: params).execute()
        return try decode([FeedItem].self, from: response.data)
    }

    // MARK: Kudos

    private struct NewKudos: Encodable {
        let postID: String
        enum CodingKeys: String, CodingKey { case postID = "post_id" }
    }

    func setKudos(_ on: Bool, for postID: UUID) async throws {
        let (client, profile) = try requireClient()
        let id = postID.uuidString.lowercased()
        if on {
            try await client.from("kudos")
                .upsert(NewKudos(postID: id), onConflict: "post_id,user_id", ignoreDuplicates: true)
                .execute()
        } else {
            try await client.from("kudos").delete()
                .eq("post_id", value: id)
                .eq("user_id", value: profile.id.uuidString.lowercased())
                .execute()
        }
    }

    // MARK: Comments

    private struct NewComment: Encodable {
        let postID: String
        let body: String
        enum CodingKeys: String, CodingKey {
            case body
            case postID = "post_id"
        }
    }

    func comments(for postID: UUID) async throws -> [PostComment] {
        let (client, _) = try requireClient()
        let response = try await client.from("comments")
            .select("id, body, created_at, author_id, profiles(username, display_name)")
            .eq("post_id", value: postID.uuidString.lowercased())
            .order("created_at", ascending: true)
            .execute()
        return try decode([PostComment].self, from: response.data)
    }

    func addComment(_ text: String, to postID: UUID) async throws {
        let (client, _) = try requireClient()
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        try await client.from("comments")
            .insert(NewComment(postID: postID.uuidString.lowercased(), body: String(body.prefix(1000))))
            .execute()
    }

    func deleteComment(_ id: UUID) async throws {
        let (client, _) = try requireClient()
        try await client.from("comments").delete().eq("id", value: id.uuidString.lowercased()).execute()
    }
}
