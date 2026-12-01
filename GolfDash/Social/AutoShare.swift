import Foundation
import SwiftData
import TrackManKit

/// Settings for posting new rounds and practice sessions to the feed
/// without opening the share sheet. Kept on this phone.
enum AutoShare {
    static let roundsKey = "autoShareRounds"
    static let sessionsKey = "autoShareSessions"
    static let visibilityKey = "autoShareVisibility"
    /// Only rounds and sessions played on or after this day are shared, so
    /// turning it on doesn't post your whole history.
    static let sinceKey = "autoShareSince"

    static var since: Date? { UserDefaults.standard.object(forKey: sinceKey) as? Date }

    /// Starts the clock the first time either switch goes on, at the start
    /// of today, so a round played this morning still counts.
    static func switchedOn() {
        guard since == nil else { return }
        UserDefaults.standard.set(Calendar.current.startOfDay(for: .now), forKey: sinceKey)
    }

    /// Clears the clock once both switches are off.
    static func switchedOff() {
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: roundsKey) && !defaults.bool(forKey: sessionsKey) {
            defaults.removeObject(forKey: sinceKey)
        }
    }
}

extension SocialSession {
    /// Shares finished rounds and practice sessions that synced since auto-share
    /// was turned on and haven't been shared yet. Quietly stops at the first
    /// failure; the next sync tries again.
    func autoShare(context: ModelContext) async {
        let defaults = UserDefaults.standard
        let rounds = defaults.bool(forKey: AutoShare.roundsKey)
        let sessions = defaults.bool(forKey: AutoShare.sessionsKey)
        guard rounds || sessions, let since = AutoShare.since, let profile else { return }
        let visibility = defaults.string(forKey: AutoShare.visibilityKey).flatMap(PostVisibility.init(rawValue:))
            ?? profile.defaultVisibility

        do {
            if rounds {
                let pending = try context.fetch(FetchDescriptor<StoredRound>(
                    predicate: #Predicate { $0.isCompleted && $0.sharedPostID == nil && $0.date >= since },
                    sortBy: [SortDescriptor(\.date)]))
                for round in pending {
                    let id = try await share(round: round.facts, visibility: visibility, caption: nil, includeHoles: true)
                    round.sharedPostID = id.uuidString
                    try context.save()
                }
            }
            if sessions {
                let pending = try context.fetch(FetchDescriptor<StoredActivity>(
                    predicate: #Predicate { $0.shotsFetched && $0.sharedPostID == nil && $0.date >= since },
                    sortBy: [SortDescriptor(\.date)]))
                for activity in pending where Metrics.isFullSwing(typename: activity.typename, kind: activity.kind) {
                    let activityID = activity.id
                    let shots = try context.fetch(FetchDescriptor<StoredShot>(
                        predicate: #Predicate { $0.activityID == activityID })).map(\.sample)
                    guard !shots.isEmpty else { continue }
                    let id = try await share(sessionID: activity.id, date: activity.date,
                                             kind: activity.kind ?? activity.typename, shots: shots,
                                             visibility: visibility, caption: nil)
                    activity.sharedPostID = id.uuidString
                    try context.save()
                }
            }
        } catch {
            // Offline or signed out: leave the rest for the next sync.
        }
    }
}
