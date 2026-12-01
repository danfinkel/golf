import Foundation
import TrackManKit

/// What a post shows, by kind.
enum PostBody: Equatable, Sendable {
    case round(RoundSummary)
    case practice(PracticeSummary)
    /// A newer app wrote a kind this version doesn't know.
    case unknown
}

/// One row of `get_feed`, or of a single post.
struct FeedItem: Decodable, Identifiable, Equatable, Sendable {
    let id: UUID
    let ownerID: UUID
    let kind: String
    let playedAt: Date
    var visibility: PostVisibility
    var caption: String?
    let body: PostBody
    let username: String
    let displayName: String
    var kudosCount: Int
    var commentCount: Int
    var kudoed: Bool

    enum CodingKeys: String, CodingKey {
        case id, kind, visibility, caption, summary, username, kudoed
        case ownerID = "owner_id"
        case playedAt = "played_at"
        case displayName = "display_name"
        case kudosCount = "kudos_count"
        case commentCount = "comment_count"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        ownerID = try c.decode(UUID.self, forKey: .ownerID)
        kind = try c.decode(String.self, forKey: .kind)
        playedAt = try c.decode(Date.self, forKey: .playedAt)
        visibility = (try? c.decode(PostVisibility.self, forKey: .visibility)) ?? .followers
        caption = try c.decodeIfPresent(String.self, forKey: .caption)
        switch kind {
        case PostKind.round.rawValue:
            body = (try? c.decode(RoundSummary.self, forKey: .summary)).map(PostBody.round) ?? .unknown
        case PostKind.practice.rawValue:
            body = (try? c.decode(PracticeSummary.self, forKey: .summary)).map(PostBody.practice) ?? .unknown
        default:
            body = .unknown
        }
        username = try c.decode(String.self, forKey: .username)
        displayName = try c.decode(String.self, forKey: .displayName)
        kudosCount = try c.decodeIfPresent(Int.self, forKey: .kudosCount) ?? 0
        commentCount = try c.decodeIfPresent(Int.self, forKey: .commentCount) ?? 0
        kudoed = try c.decodeIfPresent(Bool.self, forKey: .kudoed) ?? false
    }
}

struct PostComment: Decodable, Identifiable, Equatable, Sendable {
    let id: UUID
    let authorID: UUID
    let body: String
    let createdAt: Date
    let author: Author?

    struct Author: Decodable, Equatable, Sendable {
        let username: String
        let displayName: String

        enum CodingKeys: String, CodingKey {
            case username
            case displayName = "display_name"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, body
        case authorID = "author_id"
        case createdAt = "created_at"
        case author = "profiles"
    }
}

extension PostVisibility {
    var label: String {
        switch self {
        case .onlyMe: return "Only me"
        case .followers: return "Followers"
        case .everyone: return "Everyone"
        }
    }

    var symbol: String {
        switch self {
        case .onlyMe: return "lock.fill"
        case .followers: return "person.2.fill"
        case .everyone: return "globe"
        }
    }
}

extension StoredRound {
    var facts: RoundFacts {
        RoundFacts(id: id, date: date, isCompleted: isCompleted, courseName: courseName, teeName: teeName,
                   holesPlayed: holesPlayed, grossScore: grossScore, toPar: toPar, netScore: netScore,
                   courseHandicap: courseHandicap, outScore: outScore, inScore: inScore,
                   fairwaysHit: fairwaysHit, fairwaysLeft: fairwaysLeft, fairwaysRight: fairwaysRight,
                   greensInRegulation: greensInRegulation, putts: putts, eagles: eagles, birdies: birdies,
                   pars: pars, bogeys: bogeys, doubleBogeys: doubleBogeys, triplesOrWorse: triplesOrWorse,
                   driveAverageMeters: driveAverageMeters, driveMaxMeters: driveMaxMeters, holes: holes)
    }
}
