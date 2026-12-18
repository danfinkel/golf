import SwiftData
import SwiftUI
import TrackManKit

/// The Practice tab: routines, clubs and the deep dive on top, then every
/// practice session, newest first, so any session is two taps away.
struct PracticeTab: View {
    @EnvironmentObject private var sync: SyncService
    @Query(sort: \StoredActivity.date, order: .reverse) private var activities: [StoredActivity]
    @Query(sort: \StoredRoutine.createdAt) private var routines: [StoredRoutine]
    @Query(sort: \StoredRoutineRun.sessionDate) private var runs: [StoredRoutineRun]
    @State private var showAnalyze = false

    private var sessions: [StoredActivity] { activities.filter { ($0.strokeCount ?? 0) > 0 } }

    private struct MonthGroup: Identifiable {
        let month: Date
        let sessions: [StoredActivity]
        var id: Date { month }
    }

    /// Sessions grouped by month, newest month first.
    private var months: [MonthGroup] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: sessions) { calendar.dateInterval(of: .month, for: $0.date)?.start ?? $0.date }
        return grouped.keys.sorted(by: >).map { MonthGroup(month: $0, sessions: grouped[$0] ?? []) }
    }

    /// The latest graded score per session, to show beside it.
    private var scores: [String: Double] {
        var result: [String: Double] = [:]
        for run in runs { if let score = run.score { result[run.activityID] = score } }
        return result
    }

    private var routinesDetail: String {
        if let latest = runs.last(where: { $0.score != nil }), let score = Format.percent(latest.score) {
            return "Last graded: \(latest.routineName), \(score)"
        }
        if routines.isEmpty { return "Drills with targets, graded from a session" }
        return "\(routines.count) \(routines.count == 1 ? "routine" : "routines")"
    }

    var body: some View {
        NavigationStack {
            let scores = self.scores
            List {
                Section {
                    SyncStatusView(sync: sync)
                        .listRowBackground(Color.clear)
                }
                Section {
                    NavigationLink {
                        RoutinesView()
                    } label: {
                        toolRow("Routines", routinesDetail, systemImage: "checklist.checked")
                    }
                    NavigationLink {
                        ClubsView()
                    } label: {
                        toolRow("Clubs", "Carry, gaps and dispersion for every club", systemImage: "bag.fill")
                    }
                    Button {
                        showAnalyze = true
                    } label: {
                        HStack {
                            toolRow("Analyze", "Study path, speed, strike or ball flight across sessions",
                                    systemImage: "sparkle.magnifyingglass")
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)
                }
                if sessions.isEmpty {
                    Text("No practice sessions yet. Hit some balls on TrackMan, then pull down to refresh.")
                        .foregroundStyle(.secondary)
                }
                ForEach(months) { group in
                    Section(group.month.formatted(.dateTime.month(.wide).year())) {
                        ForEach(group.sessions) { session in
                            NavigationLink(value: PracticeSessionRoute(activityID: session.id)) {
                                PracticeSessionRow(session: session, score: scores[session.id])
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.ground.ignoresSafeArea())
            .navigationDestination(for: PracticeSessionRoute.self) { route in
                PracticeSessionPage(activityID: route.activityID)
            }
            .refreshesFromTrackMan()
            .navigationTitle("Practice")
            .settingsButton()
            .tabRoot()
            .fullScreenCover(isPresented: $showAnalyze) {
                DeepDiveFlow()
                    .themed()
            }
        }
    }

    private func toolRow(_ title: String, _ detail: String, systemImage: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundStyle(Theme.pine)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(Theme.ink)
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

/// One session in the Practice list: date, kind, shots, and its grade if a
/// routine was graded from it.
struct PracticeSessionRow: View {
    let session: StoredActivity
    var score: Double?

    var body: some View {
        HStack(spacing: 12) {
            ActivityKindIcon(kind: .practice)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.date, format: .dateTime.weekday(.abbreviated).month().day())
                    .foregroundStyle(Theme.ink)
                Text("\(Metrics.kindLabel(session.kind ?? session.typename)) · \(session.date.formatted(.dateTime.hour().minute()))")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(session.strokeCount ?? 0) shots").monospacedDigit().foregroundStyle(.secondary)
                if let score, let text = Format.percent(score) {
                    Label(text, systemImage: "checklist.checked")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.pine)
                }
            }
        }
    }
}
