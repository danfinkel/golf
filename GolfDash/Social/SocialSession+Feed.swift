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
        let options = SharingOptions(includeHandicap: NetSharing.isOn, includeHoles: includeHoles)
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

    // MARK: Net score

    private struct SharedRound: Decodable {
        let id: UUID
        let sourceID: String
        let summary: RoundSummary

        enum CodingKeys: String, CodingKey {
            case id, summary
            case sourceID = "source_id"
        }
    }

    /// Brings rounds you've already shared in line with "Share your net
    /// score": on adds it to the past week's posts, for the leaderboard; off
    /// takes it off every post. Captions and who can see them stay as they are.
    func updateSharedNet(_ on: Bool, rounds: [RoundFacts]) async throws {
        let (client, profile) = try requireClient()
        var query = client.from("posts")
            .select("id, source_id, summary")
            .eq("owner_id", value: profile.id.uuidString.lowercased())
            .eq("kind", value: PostKind.round.rawValue)
        if on {
            query = query.gte("played_at", value: ISO8601DateFormatter().string(from: WeeklyLeaderboard.start()))
        }
        let response = try await query.execute()
        let bySource = Dictionary(rounds.map { (PostSummaries.sourceID(forTrackManID: $0.id), $0) },
                                  uniquingKeysWith: { first, _ in first })
        for post in try decode([SharedRound].self, from: response.data) {
            // A round no longer on this phone has no net score to add.
            if on && bySource[post.sourceID] == nil { continue }
            let summary = post.summary.withHandicap(from: on ? bySource[post.sourceID] : nil)
            guard summary != post.summary else { continue }
            try await client.from("posts")
                .update(["summary": summary])
                .eq("id", value: post.id.uuidString.lowercased())
                .execute()
        }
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
    func feedPage(after last: FeedItem? = nil, pageSize: Int = SocialSession.feedPageSize) async throws -> [FeedItem] {
        #if DEBUG
        if SampleFeed.isOn { return try last == nil ? SampleFeed.items() : [] }
        #endif
        let (client, _) = try requireClient()
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let params = FeedParams(beforePlayedAt: last.map { formatter.string(from: $0.playedAt) },
                                beforeID: last?.id.uuidString.lowercased(),
                                pageSize: pageSize)
        let response = try await client.rpc("get_feed", params: params).execute()
        return try decode([FeedItem].self, from: response.data)
    }

    /// Everything in the feed played since `start`, for the leaderboard.
    func feedItems(since start: Date) async throws -> [FeedItem] {
        // The most the server returns at once.
        let pageSize = 50
        var found: [FeedItem] = []
        var last: FeedItem?
        // A ceiling of 1,000 posts, far more than a week holds.
        for _ in 0..<20 {
            let page = try await feedPage(after: last, pageSize: pageSize)
            found += page.filter { $0.playedAt >= start }
            guard page.count == pageSize, let oldest = page.last, oldest.playedAt >= start else { break }
            last = oldest
        }
        return found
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
        #if DEBUG
        if SampleFeed.isOn { return [] }
        #endif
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
