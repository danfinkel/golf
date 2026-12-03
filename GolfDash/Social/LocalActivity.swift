import Foundation
import SwiftData
import TrackManKit

/// A finished round or practice session on this phone that hasn't been
/// posted yet. The feed shows these to you alone, alongside your posts and
/// those of people you follow, so your own activity is always there.
/// Nothing here leaves the phone until you tap Share.
struct LocalActivity: Identifiable {
    let id: String
    let date: Date
    let body: PostBody
    let subject: ShareSubject

    /// "Played a round", "Practice session", as on a post.
    var kindPhrase: String {
        switch body {
        case .round(let r): return r.holesPlayed == 9 ? "Played 9 holes" : "Played a round"
        case .practice: return "Practice session"
        case .unknown: return "Activity"
        }
    }
}

enum LocalActivityFeed {
    /// Settings switch: show unshared rounds and sessions in your feed.
    static let showKey = "feedShowsUnsharedActivity"
    /// The most unshared items the feed lists, newest first, so a long
    /// history doesn't bury your friends' posts.
    static let limit = 30

    /// Your unshared, finished rounds and full-swing practice sessions,
    /// newest first. Anything that already has a post in `posted` (matched
    /// by kind and time, for rounds shared before a reinstall) is left out.
    @MainActor
    static func unshared(context: ModelContext, posted: [FeedItem], myID: UUID) -> [LocalActivity] {
        var result: [LocalActivity] = []

        var roundQuery = FetchDescriptor<StoredRound>(
            predicate: #Predicate { $0.sharedPostID == nil },
            sortBy: [SortDescriptor(\.date, order: .reverse)])
        roundQuery.fetchLimit = limit * 2
        for round in (try? context.fetch(roundQuery)) ?? [] where round.isFinished {
            guard let summary = PostSummaries.round(round.facts) else { continue }
            result.append(LocalActivity(id: "round:\(round.id)", date: round.date,
                                        body: .round(summary), subject: .round(round)))
        }

        var sessionQuery = FetchDescriptor<StoredActivity>(
            predicate: #Predicate { $0.shotsFetched && $0.sharedPostID == nil },
            sortBy: [SortDescriptor(\.date, order: .reverse)])
        sessionQuery.fetchLimit = limit * 2
        for activity in (try? context.fetch(sessionQuery)) ?? []
        where Metrics.isFullSwing(typename: activity.typename, kind: activity.kind) {
            let activityID = activity.id
            let shots = ((try? context.fetch(FetchDescriptor<StoredShot>(
                predicate: #Predicate { $0.activityID == activityID }))) ?? []).map(\.sample)
            guard !shots.isEmpty else { continue }
            let summary = PostSummaries.practice(kind: activity.kind ?? activity.typename, shots: shots)
            result.append(LocalActivity(id: "session:\(activity.id)", date: activity.date,
                                        body: .practice(summary), subject: .session(activity, shots: shots)))
        }

        let mine = posted.filter { $0.ownerID == myID }
        return Array(
            result
                .filter { local in !mine.contains { $0.matches(local) } }
                .sorted { $0.date > $1.date }
                .prefix(limit))
    }

    /// Clears the shared mark on whatever round or session a deleted post
    /// came from, so it shows in your feed again as unshared.
    @MainActor
    static func forgetPost(_ postID: UUID, context: ModelContext) {
        let id: String? = postID.uuidString
        let lower: String? = postID.uuidString.lowercased()
        let rounds = (try? context.fetch(FetchDescriptor<StoredRound>(
            predicate: #Predicate { $0.sharedPostID == id || $0.sharedPostID == lower }))) ?? []
        rounds.forEach { $0.sharedPostID = nil }
        let sessions = (try? context.fetch(FetchDescriptor<StoredActivity>(
            predicate: #Predicate { $0.sharedPostID == id || $0.sharedPostID == lower }))) ?? []
        sessions.forEach { $0.sharedPostID = nil }
        if !rounds.isEmpty || !sessions.isEmpty { try? context.save() }
    }
}

private extension FeedItem {
    /// The same activity: same kind, played within a minute.
    func matches(_ local: LocalActivity) -> Bool {
        let sameKind: Bool
        switch (body, local.body) {
        case (.round, .round), (.practice, .practice): sameKind = true
        default: sameKind = false
        }
        return sameKind && abs(playedAt.timeIntervalSince(local.date)) < 60
    }
}
