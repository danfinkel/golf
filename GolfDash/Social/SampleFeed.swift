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
