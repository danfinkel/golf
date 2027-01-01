import Foundation
import Supabase
import TrackManKit

/// Compete's calls to the server. Each one is a function there that checks
/// who's asking; its error messages are ready to show.
extension SocialSession {
    private func call(_ function: String, _ params: some Encodable & Sendable) async throws -> Data {
        guard let client, profile != nil else { throw SocialError.notSignedIn }
        return try await client.rpc(function, params: params).execute().data
    }

    private struct ChallengeID: Encodable, Sendable { let challenge: UUID }

    func challenges() async throws -> [Challenge] {
        #if DEBUG
        if SampleFeed.isOn { return SampleFeed.challenges }
        #endif
        struct Nothing: Encodable, Sendable {}
        let data = try await call("get_challenges", Nothing())
        return try PostSummaries.decoder().decode([Challenge].self, from: data)
    }

    /// What someone picks when daring friends to beat a round.
    struct NewChallenge: Encodable, Sendable {
        var players: [UUID]
        var entry: ChallengeEntry
        /// Nil for any course.
        var course: String?
        var holes: ChallengeHoles
        var metric: ChallengeMetric
        var message: String?
        var days: Int

        enum CodingKeys: String, CodingKey { case players, entry, course, holes, metric, message, days }

        // Every key is sent, nulls too: the server tells its functions apart
        // by the names they're called with.
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(players, forKey: .players)
            try c.encode(WireEntry(entry), forKey: .entry)
            try c.encode(course, forKey: .course)
            try c.encode(holes, forKey: .holes)
            try c.encode(metric, forKey: .metric)
            try c.encode(message, forKey: .message)
            try c.encode(days, forKey: .days)
        }
    }

    /// An entry with its date as ISO 8601 text, whatever encoder writes it.
    private struct WireEntry: Encodable, Sendable {
        let entry: ChallengeEntry
        init(_ entry: ChallengeEntry) { self.entry = entry }

        func encode(to encoder: Encoder) throws {
            try entry.encode(to: encoder)
            var c = encoder.container(keyedBy: ChallengeEntry.CodingKeys.self)
            try c.encode(ISO8601DateFormatter().string(from: entry.playedAt), forKey: .playedAt)
        }
    }

    func send(_ challenge: NewChallenge) async throws {
        #if DEBUG
        if SampleFeed.isOn { return SampleFeed.send(challenge) }
        #endif
        let id = try JSONDecoder().decode(UUID.self, from: try await call("send_challenge", challenge))
        notifyPlayers(of: id)
    }

    /// Takes on a round a friend shared. Returns the challenge's id.
    func takeOn(_ post: FeedItem) async throws -> UUID {
        #if DEBUG
        if SampleFeed.isOn { return SampleFeed.takeOn(post) }
        #endif
        struct Params: Encodable, Sendable { let post: UUID }
        return try JSONDecoder().decode(UUID.self, from: try await call("take_on", Params(post: post.id)))
    }

    /// Goes after the round a friend played in a challenge.
    func chase(_ player: UUID, in challenge: UUID) async throws -> UUID {
        #if DEBUG
        if SampleFeed.isOn { return SampleFeed.chase(player, in: challenge) }
        #endif
        struct Params: Encodable, Sendable { let challenge: UUID; let player: UUID }
        return try JSONDecoder().decode(UUID.self, from: try await call("chase_round", Params(challenge: challenge, player: player)))
    }

    func answer(_ challenge: UUID, accept: Bool, hasNet: Bool) async throws {
        #if DEBUG
        if SampleFeed.isOn { return SampleFeed.answer(challenge, accept: accept) }
        #endif
        struct Params: Encodable, Sendable {
            let challenge: UUID
            let accept: Bool
            let hasNet: Bool
            enum CodingKeys: String, CodingKey {
                case challenge, accept
                case hasNet = "has_net"
            }
        }
        _ = try await call("answer_challenge", Params(challenge: challenge, accept: accept, hasNet: hasNet))
    }

    func enter(_ entry: ChallengeEntry, in challenge: UUID) async throws {
        #if DEBUG
        if SampleFeed.isOn { return SampleFeed.enter(entry, in: challenge) }
        #endif
        struct Params: Encodable, Sendable { let challenge: UUID; let entry: WireEntry }
        _ = try await call("enter_challenge_round", Params(challenge: challenge, entry: WireEntry(entry)))
        notifyPlayers(of: challenge)
    }

    /// "Wrong round": takes yours out, so another can count.
    func removeRound(from challenge: UUID) async throws {
        #if DEBUG
        if SampleFeed.isOn { return SampleFeed.enter(nil, in: challenge) }
        #endif
        _ = try await call("remove_challenge_round", ChallengeID(challenge: challenge))
    }

    func leave(_ challenge: UUID) async throws {
        #if DEBUG
        if SampleFeed.isOn { return SampleFeed.leave(challenge) }
        #endif
        _ = try await call("leave_challenge", ChallengeID(challenge: challenge))
    }

    // MARK: Notifications

    /// Has the server tell whoever should hear about what just happened. It
    /// decides who that is. Nothing waits for it, and a missed notification
    /// costs nothing: the challenge is in the app either way.
    private func notifyPlayers(of challenge: UUID) {
        guard let client else { return }
        Task {
            try? await client.functions.invoke("challenge-push", options: FunctionInvokeOptions(body: ["challenge": challenge.uuidString.lowercased()]))
        }
    }

    func savePushToken(_ token: String, sandbox: Bool) async throws {
        struct Params: Encodable, Sendable { let token: String; let sandbox: Bool }
        _ = try await call("save_push_token", Params(token: token, sandbox: sandbox))
    }

    func removePushToken(_ token: String) async throws {
        struct Params: Encodable, Sendable { let token: String }
        _ = try await call("remove_push_token", Params(token: token))
    }

    /// People who follow you, by name: the ones you can challenge.
    func followers() async throws -> [GolferSummary] {
        #if DEBUG
        if SampleFeed.isOn { return SampleFeed.friends }
        #endif
        guard let client, let profile else { throw SocialError.notSignedIn }
        struct Row: Decodable { let follower: GolferSummary? }
        let response = try await client.from("follows")
            .select("follower:profiles!follows_follower_id_fkey(id, username, display_name)")
            .eq("followee_id", value: profile.id.uuidString.lowercased())
            .eq("status", value: "accepted")
            .execute()
        return try PostSummaries.decoder().decode([Row].self, from: response.data).compactMap(\.follower)
            .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }
}
