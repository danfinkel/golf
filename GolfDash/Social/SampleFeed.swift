#if DEBUG
import Foundation
import TrackManKit

/// A made-up feed for the acceptance tests, which can't sign in. Turned on
/// with the launch arguments `-sampleFeed YES`; not in release builds.
enum SampleFeed {
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "sampleFeed") }
    /// `-sampleFeedSignedOut YES` starts at sign-in, to test the password reset.
    static var startsSignedOut: Bool { UserDefaults.standard.bool(forKey: "sampleFeedSignedOut") }
    /// `-sampleFeedListing YES` uses everyday names, for the App Store screenshots.
    private static var isListing: Bool { UserDefaults.standard.bool(forKey: "sampleFeedListing") }
    /// The only reset code the made-up feed accepts.
    static let resetCode = "123456"

    static let profile = SocialProfile(id: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!,
                                       username: "sample_golfer", displayName: "Sample Golfer",
                                       avatarPath: nil, handicap: nil,
                                       approveFollowers: true, defaultVisibility: .followers)

    static func items() throws -> [FeedItem] {
        let rows = [
            round(1, golfer: 2, "maya_test", "Maya Test", daysAgo: 1, gross: 79, net: 74),
            round(2, golfer: 3, "sam_test", "Sam Test", daysAgo: 2, gross: 88, net: 69),
            // Doesn't share a net score.
            round(3, golfer: 4, "lee_test", "Lee Test", daysAgo: 3, gross: 84, net: nil),
            round(4, golfer: 2, "maya_test", "Maya Test", daysAgo: 4, gross: 41, net: 39, holes: 9),
            // Too old for the leaderboard, though it's the lowest score.
            round(5, golfer: 3, "sam_test", "Sam Test", daysAgo: 9, gross: 70, net: 52),
        ]
        return try PostSummaries.decoder().decode([FeedItem].self, from: JSONSerialization.data(withJSONObject: rows))
    }

    private static let listingNames: [String: (username: String, name: String)] = [
        "maya_test": ("maya_golfs", "Maya R."), "sam_test": ("sam_on_the_tee", "Sam K."), "lee_test": ("lee_plays", "Lee T."),
    ]

    private static func round(_ number: Int, golfer: Int, _ username: String, _ name: String, daysAgo: Double,
                              gross: Int, net: Int?, holes: Int = 18) -> [String: Any] {
        let listed = isListing ? listingNames[username] : nil
        let course = isListing ? DemoData.courseName : "Pine Hollow GC"
        var summary: [String: Any] = ["course": course, "tee": "Blue", "holes_played": holes,
                                      "par": holes * 4, "gross": gross, "to_par": gross - holes * 4, "putts": holes * 2]
        if let net {
            summary["net"] = net
            summary["course_handicap"] = gross - net
        }
        let playedAt = Date().addingTimeInterval(-daysAgo * 86_400)
        return ["id": "00000000-0000-4000-9000-00000000000\(number)",
                "owner_id": "00000000-0000-4000-8000-00000000000\(golfer)",
                "kind": "round", "visibility": "followers", "played_at": ISO8601DateFormatter().string(from: playedAt),
                "summary": summary, "username": listed?.username ?? username, "display_name": listed?.name ?? name]
    }
}
#endif

#if DEBUG
/// Made-up challenges, changed in place by the same taps that would call the
/// server.
@MainActor
extension SampleFeed {
    static let friends: [GolferSummary] = [lee, maya, sam].map { GolferSummary(id: $0.id, username: $0.username, displayName: $0.name) }
    private static let maya = golfer(2, "maya_test", "Maya Test")
    private static let sam = golfer(3, "sam_test", "Sam Test")
    private static let lee = golfer(4, "lee_test", "Lee Test")
    private static let pars = [4, 4, 3, 5, 4, 4, 5, 3, 4]

    static var challenges: [Challenge] = isListing ? [] : [
        // A dare to answer.
        made(1, by: maya, course: "Pine Hollow GC", .front, message: "Loser buys breakfast", daysAgo: 0, entry: front([5, 5, 4, 6, 4, 5, 6, 3, 5], net: 37),
             chasing: [player(me, .invited)]),
        // Accepted an hour ago and still to play.
        made(2, by: sam, course: "Cedar Ridge", .front, daysAgo: 0.04, entry: front([5, 4, 4, 6, 4, 5, 7, 3, 5], net: 34),
             chasing: [player(me, .accepted), player(lee, .invited)]),
        // Both played, and the result not watched yet.
        made(3, by: maya, course: "Cedar Ridge", .front, daysAgo: 6, entry: front([5, 4, 4, 6, 4, 5, 7, 3, 5], net: 34),
             chasing: [player(me, .accepted, front([5, 5, 3, 5, 4, 4, 5, 4, 4], net: 33, indexes: [1, 3, 17, 5, 7, 13, 9, 15, 11]))]),
        // The sample rounds are at "Sample Pines Golf Club", so this one asks.
        made(4, by: lee, course: "Sample Pines", .eighteen, daysAgo: 20, lasting: 30,
             entry: ChallengeEntry(playedAt: .now.addingTimeInterval(-21 * 86_400), course: "Sample Pines", tee: "White", gross: 84, toPar: 12),
             metric: .gross, chasing: [player(me, .accepted)]),
    ]

    static func send(_ new: SocialSession.NewChallenge) {
        let players = friends.filter { new.players.contains($0.id) }.map {
            ChallengePlayer(id: $0.id, username: $0.username, displayName: $0.displayName, status: .invited)
        }
        add(Challenge(id: UUID(), creatorID: profile.id, targetID: profile.id, course: new.course, holes: new.holes, metric: new.metric,
                      message: new.message, createdAt: .now, endsAt: .now.addingTimeInterval(Double(new.days) * 86_400),
                      players: [ChallengePlayer(id: profile.id, username: profile.username, displayName: profile.displayName,
                                                status: .accepted, acceptedAt: .now, entry: new.entry)] + players))
    }

    static func takeOn(_ post: FeedItem) -> UUID {
        let round = post.roundSummary
        return start(against: ChallengePlayer(id: post.ownerID, username: post.username, displayName: post.displayName, status: .accepted,
                                              acceptedAt: .now, entry: ChallengeEntry(playedAt: post.playedAt, course: round?.course, tee: round?.tee,
                                                                                     gross: round?.gross ?? 0, net: round?.net, toPar: round?.toPar)),
                     course: round?.course, holes: round?.holesPlayed == 18 ? .eighteen : .nine, metric: round?.net == nil ? .gross : .net)
    }

    static func chase(_ player: UUID, in id: UUID) -> UUID {
        guard let old = challenges.first(where: { $0.id == id }), let target = old.player(player) else { return id }
        return start(against: target, course: old.course, holes: old.holes, metric: old.metric)
    }

    static func answer(_ id: UUID, accept: Bool) {
        change(id) { player in
            player.status = accept ? .accepted : .declined
            player.acceptedAt = accept ? .now : nil
        }
        if !accept { leave(id) }
    }

    static func enter(_ entry: ChallengeEntry?, in id: UUID) { change(id) { $0.entry = entry } }
    static func leave(_ id: UUID) { challenges.removeAll { $0.id == id } }

    private static func add(_ challenge: Challenge) { challenges.insert(challenge, at: 0) }

    private static func change(_ id: UUID, _ edit: (inout ChallengePlayer) -> Void) {
        guard let index = challenges.firstIndex(where: { $0.id == id }),
              let mine = challenges[index].players.firstIndex(where: { $0.id == profile.id }) else { return }
        edit(&challenges[index].players[mine])
    }

    private static func start(against target: ChallengePlayer, course: String?, holes: ChallengeHoles, metric: ChallengeMetric) -> UUID {
        let id = UUID()
        add(Challenge(id: id, creatorID: profile.id, targetID: target.id, course: course, holes: holes, metric: metric, createdAt: .now,
                      endsAt: .now.addingTimeInterval(14 * 86_400),
                      players: [target, ChallengePlayer(id: profile.id, username: profile.username, displayName: profile.displayName,
                                                        status: .accepted, acceptedAt: .now)]))
        return id
    }

    private typealias Golfer = (id: UUID, username: String, name: String)
    private static var me: Golfer { (profile.id, profile.username, profile.displayName) }
    private static func golfer(_ number: Int, _ username: String, _ name: String) -> Golfer {
        (UUID(uuidString: "00000000-0000-4000-8000-00000000000\(number)")!, username, name)
    }

    private static func player(_ golfer: Golfer, _ status: ChallengePlayer.Status, _ entry: ChallengeEntry? = nil) -> ChallengePlayer {
        ChallengePlayer(id: golfer.id, username: golfer.username, displayName: golfer.name, status: status, entry: entry)
    }

    private static func front(_ scores: [Int], net: Int, indexes: [Int]? = nil) -> ChallengeEntry {
        let gross = scores.reduce(0, +)
        return ChallengeEntry(playedAt: .now.addingTimeInterval(-3 * 86_400), course: "Cedar Ridge", tee: "Blue", gross: gross, net: net, toPar: gross - 36,
                              holes: scores.enumerated().map { .init(number: $0.offset + 1, par: pars[$0.offset], score: $0.element, index: indexes?[$0.offset]) })
    }

    private static func made(_ number: Int, by target: Golfer, course: String, _ holes: ChallengeHoles, message: String? = nil, daysAgo: Double,
                             lasting days: Double = 14, entry: ChallengeEntry, metric: ChallengeMetric = .net, chasing: [ChallengePlayer]) -> Challenge {
        let start = Date.now.addingTimeInterval(-daysAgo * 86_400)
        let chasers = chasing.map { player in
            var player = player
            player.acceptedAt = player.status == .accepted ? start : nil
            return player
        }
        return Challenge(id: UUID(uuidString: "00000000-0000-4000-a000-00000000000\(number)")!, creatorID: target.id, targetID: target.id,
                         course: course, holes: holes, metric: metric, message: message, createdAt: start,
                         endsAt: start.addingTimeInterval(days * 86_400),
                         players: [player(target, .accepted, entry)] + chasers)
    }
}
#endif
