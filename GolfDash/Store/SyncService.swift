import Foundation
import SwiftData
import TrackManKit

/// Pulls new rounds and activities from TrackMan into SwiftData.
@MainActor
final class SyncService: ObservableObject {
    @Published private(set) var isSyncing = false
    @Published private(set) var lastError: String?
    /// "Loading shots 3 of 40" while session shots download.
    @Published private(set) var progress: String?
    @Published private(set) var lastSynced: Date? = UserDefaults.standard.object(forKey: SyncService.lastSyncedKey) as? Date

    /// The player's TrackMan handicap from the last successful sync.
    @Published private(set) var handicap: Double? = UserDefaults.standard.object(forKey: SyncService.handicapKey) as? Double

    /// Bump when the shot query gains fields, so old sessions refetch.
    static let shotFieldsVersion = 3

    /// Why the handicap history did not load, shown on the Handicap screen.
    @Published private(set) var handicapIssue: String?

    /// What happened to club data on course shots in the last round
    /// download, shown in Settings: how many shots had it, or why TrackMan
    /// refused the fields.
    @Published private(set) var courseClubData: String? = UserDefaults.standard.string(forKey: SyncService.courseClubDataKey)

    private static let courseClubDataKey = "courseClubData"
    private static let lastSyncedKey = "lastSynced"
    private static let handicapKey = "trackmanHandicap"

    func sync(session: AppSession, context: ModelContext, fullResync: Bool = false) async {
        guard !isSyncing else { return }
        isSyncing = true
        lastError = nil
        if session.isDemo {
            loadDemo(context: context, fullResync: fullResync)
            isSyncing = false
            return
        }
        // Run in a task of its own: SwiftUI cancels a pull-to-refresh or
        // .task when the view updates or goes away, which used to abort long
        // syncs with "cancelled" and throw away the rounds fetched so far.
        await Task { await run(session: session, context: context, fullResync: fullResync) }.value
        isSyncing = false
    }

    private func run(session: AppSession, context: ModelContext, fullResync: Bool) async {
        do {
            // Sorts sessions synced by older versions, even when offline.
            try? SessionSorting.run(context: context)
            let knownRounds = Set(try context.fetch(FetchDescriptor<StoredRound>()).map(\.id))
            let knownActivities = Set(try context.fetch(FetchDescriptor<StoredActivity>()).map(\.id))
            let api = session.api

            // Rounds stored before scorecards were synced need one full pass.
            let missingHoles = try context.fetch(FetchDescriptor<StoredRound>()).contains { $0.holesData == nil || $0.holesVersion < StoredRound.currentHolesVersion }
            var clubRejection: String?
            let cards = try await Paging.fetchNew(knownIDs: knownRounds, fullResync: fullResync || missingHoles) { (skip: Int, take: Int) async throws -> [Scorecard] in
                let page = try await api.scorecardsReportingClubFields(skip: skip, take: take)
                if let reason = page.clubFieldsRejection { clubRejection = reason }
                return page.cards
            }
            recordCourseClubData(cards: cards, rejection: clubRejection)
            let activities = try await Paging.fetchNew(knownIDs: knownActivities, fullResync: fullResync) { skip, take in
                try await api.activities(skip: skip, take: take)
            }

            try upsert(cards, into: context)
            try upsert(activities, into: context)
            try context.save()
            // The handicap is a bonus: a failure here must not fail the sync.
            if let hcp = try? await api.handicap() {
                handicap = hcp
                UserDefaults.standard.set(hcp, forKey: Self.handicapKey)
            }
            // History is a bonus too.
            do {
                try await syncHandicapHistory(api: api, context: context)
                try context.save()
                handicapIssue = nil
            } catch let error as AuthError {
                throw error
            } catch {
                handicapIssue = error.localizedDescription
            }
            try await fetchShots(api: api, context: context)
            try SessionSorting.run(context: context)

            let now = Date()
            lastSynced = now
            UserDefaults.standard.set(now, forKey: Self.lastSyncedKey)
        } catch {
            lastError = error.localizedDescription
            await session.handle(error)
        }
    }

    /// Fills the store with sample data in demo mode: on the first sync,
    /// on a full resync, and when the sample rounds have gone stale, so the
    /// time filters always have recent data.
    private func loadDemo(context: ModelContext, fullResync: Bool) {
        var newest = FetchDescriptor<StoredRound>(sortBy: [SortDescriptor(\StoredRound.date, order: .reverse)])
        newest.fetchLimit = 1
        let latest = (try? context.fetch(newest))?.first?.date
        let stale = latest.map { Date().timeIntervalSince($0) > 10 * 24 * 3600 } ?? true
        if fullResync || stale {
            try? context.delete(model: StoredRound.self)
            try? context.delete(model: StoredActivity.self)
            try? context.delete(model: StoredShot.self)
            try? context.delete(model: StoredHandicap.self)
            // Sample sessions get new shots, so pin distances entered on them no longer fit.
            let prefix = DemoData.idPrefix
            for entered in (try? context.fetch(FetchDescriptor<StoredTargetPractice>())) ?? [] where entered.activityID.hasPrefix(prefix) {
                context.delete(entered)
            }
            let demo = DemoData()
            for card in demo.scorecards {
                guard let date = card.date else { continue }
                let round = StoredRound(id: card.id, date: date)
                context.insert(round)
                round.update(from: card, date: date)
            }
            for activity in demo.activities {
                guard let date = activity.date else { continue }
                let stored = StoredActivity(id: activity.id, typename: activity.typename, date: date)
                context.insert(stored)
                stored.update(from: activity, date: date)
                for (number, stroke) in (demo.strokes[activity.id] ?? []).enumerated() {
                    context.insert(StoredShot(activityID: activity.id, index: number, sessionDate: date, stroke: stroke))
                }
                stored.shotsFetched = true
                stored.shotFieldsVersion = Self.shotFieldsVersion
            }
            for record in demo.handicapHistory {
                guard let date = record.date, let value = record.hcpNew else { continue }
                context.insert(StoredHandicap(record: record, date: date, value: value))
            }
            try? context.save()
            try? SessionSorting.run(context: context)
            handicap = demo.currentHandicap
            UserDefaults.standard.set(demo.currentHandicap, forKey: Self.handicapKey)
            courseClubData = nil
            handicapIssue = nil
        }
        let now = Date()
        lastSynced = now
        UserDefaults.standard.set(now, forKey: Self.lastSyncedKey)
    }

    private func recordCourseClubData(cards: [Scorecard], rejection: String?) {
        let shots = cards.flatMap { $0.holes ?? [] }.flatMap { $0.shots ?? [] }
        guard !shots.isEmpty || rejection != nil else { return }
        let withClub = shots.filter { $0.measurement?.clubPath != nil || $0.measurement?.faceAngle != nil }.count
        let withStrike = shots.filter { $0.strike != nil }.count
        var status: String
        if let rejection {
            status = "TrackMan refused the club fields: \(rejection)"
        } else if withClub == 0 {
            status = "TrackMan accepted the request but sent no club data for \(shots.count) course shots."
        } else {
            status = "Club data on \(withClub) of \(shots.count) course shots."
        }
        if !shots.isEmpty, rejection == nil {
            status += withStrike == 0 ? " No strike locations on the face." : " Strike location on \(withStrike)."
        }
        courseClubData = status
        UserDefaults.standard.set(status, forKey: Self.courseClubDataKey)
    }

    func clearCache(context: ModelContext) {
        try? context.delete(model: StoredRound.self)
        try? context.delete(model: StoredActivity.self)
        try? context.delete(model: StoredShot.self)
        try? context.delete(model: StoredHandicap.self)
        try? context.save()
        lastSynced = nil
        handicap = nil
        UserDefaults.standard.removeObject(forKey: Self.lastSyncedKey)
        UserDefaults.standard.removeObject(forKey: Self.handicapKey)
    }

    /// Stores TrackMan's handicap history: adds new entries and updates which
    /// ones the current handicap is averaged from, which every round can change.
    private func syncHandicapHistory(api: TrackManAPI, context: ModelContext) async throws {
        let stored = try context.fetch(FetchDescriptor<StoredHandicap>())
        let known = Set(stored.map(\.id))
        let records = try await Paging.fetchNew(knownIDs: known, fullResync: false) { skip, take in
            try await api.handicapHistory(skip: skip, take: take)
        }
        // The first page always covers the 20 rounds the average can draw on,
        // so a stored entry that wasn't fetched is no longer in it.
        if !records.isEmpty {
            let fetched = Dictionary(records.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            for entry in stored {
                let isInAverage: Bool?
                if let record = fetched[entry.id] { isInAverage = record.isInAvg } else { isInAverage = false }
                if entry.isInAverage != isInAverage { entry.isInAverage = isInAverage }
            }
        }
        for record in records where !known.contains(record.id) {
            // Some records carry only the old value; skip ones with neither.
            guard let date = record.date, let value = record.hcpNew ?? record.hcpOld else { continue }
            context.insert(StoredHandicap(record: record, date: date, value: value))
        }
    }

    /// Downloads shots for practice sessions not fetched yet, newest first,
    /// saving as it goes so an interrupted sync keeps its progress.
    private func fetchShots(api: TrackManAPI, context: ModelContext) async throws {
        defer { progress = nil }
        let pending = try context.fetch(FetchDescriptor<StoredActivity>(sortBy: [SortDescriptor(\StoredActivity.date, order: .reverse)]))
            .filter { $0.roundID == nil && (!$0.shotsFetched || $0.shotFieldsVersion < Self.shotFieldsVersion) && ($0.strokeCount ?? 0) > 0 && Metrics.isFullSwing(typename: $0.typename, kind: $0.kind) }
        for (index, activity) in pending.enumerated() {
            progress = "Loading shots, session \(index + 1) of \(pending.count)"
            let strokes: [Stroke]
            do {
                strokes = try await api.strokes(activityID: activity.id)
            } catch let error as AuthError {
                throw error
            } catch {
                continue // Try this session again on the next sync.
            }
            for (number, stroke) in strokes.enumerated() {
                context.insert(StoredShot(activityID: activity.id, index: number, sessionDate: activity.date, stroke: stroke))
            }
            activity.shotsFetched = true
            activity.shotFieldsVersion = Self.shotFieldsVersion
            if index % 10 == 9 { try context.save() }
        }
        try context.save()
    }

    private func upsert(_ cards: [Scorecard], into context: ModelContext) throws {
        var existing = Dictionary(try context.fetch(FetchDescriptor<StoredRound>()).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for card in cards {
            guard let date = card.date else { continue }
            let round = existing[card.id] ?? {
                let created = StoredRound(id: card.id, date: date)
                context.insert(created)
                return created
            }()
            existing[card.id] = round
            round.update(from: card, date: date)
        }
    }

    private func upsert(_ activities: [Activity], into context: ModelContext) throws {
        var existing = Dictionary(try context.fetch(FetchDescriptor<StoredActivity>()).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for activity in activities {
            guard let date = activity.date else { continue }
            let stored = existing[activity.id] ?? {
                let created = StoredActivity(id: activity.id, typename: activity.typename, date: date)
                context.insert(created)
                return created
            }()
            existing[activity.id] = stored
            stored.update(from: activity, date: date)
        }
    }
}
