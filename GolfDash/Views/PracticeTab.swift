import SwiftData
import SwiftUI
import TrackManKit

/// The Practice tab. Each part shows its own content so it explains itself:
/// the routine for your next range session, your yardages by club, then
/// every practice session, newest first, with Compare to study several.
struct PracticeTab: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var sync: SyncService
    @Query(filter: #Predicate<StoredActivity> { $0.roundID == nil }, sort: \StoredActivity.date, order: .reverse) private var activities: [StoredActivity]
    @Query(sort: \StoredRoutine.createdAt) private var routines: [StoredRoutine]
    @Query(sort: \StoredRoutineRun.sessionDate) private var runs: [StoredRoutineRun]
    @Query private var stars: [StoredStar]
    @State private var starredOnly = false
    @AppStorage(NextRoutine.storageKey) private var nextRoutineID = ""
    @State private var showAnalyze = false
    @State private var choosingRoutine = false
    @State private var openedRoutine: StoredRoutine?
    @State private var showYardages = false

    private var sessions: [StoredActivity] { activities.filter { ($0.strokeCount ?? 0) > 0 } }

    private struct MonthGroup: Identifiable {
        let month: Date
        let sessions: [StoredActivity]
        var id: Date { month }
    }

    /// Sessions grouped by month, newest month first.
    private func months(of sessions: [StoredActivity]) -> [MonthGroup] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: sessions) { calendar.dateInterval(of: .month, for: $0.date)?.start ?? $0.date }
        return grouped.keys.sorted(by: >).map { MonthGroup(month: $0, sessions: grouped[$0] ?? []) }
    }

    /// The latest graded run per session, to show beside it.
    private var gradedRuns: [String: StoredRoutineRun] {
        var result: [String: StoredRoutineRun] = [:]
        for run in runs where run.score != nil { result[run.activityID] = run }
        return result
    }

    private var nextRoutine: StoredRoutine? {
        NextRoutine.resolve(pickedID: nextRoutineID, routines: routines, runs: runs)
    }

    var body: some View {
        NavigationStack {
            let gradedRuns = self.gradedRuns
            let nextRoutine = self.nextRoutine
            let starred = stars.itemIDs
            let months = self.months(of: starredOnly ? sessions.filter { starred.contains($0.id) } : sessions)
            List {
                Section {
                    SyncStatusView(sync: sync)
                        // The sample data banner is as wide as the cards.
                        .listRowInsets(session.isDemo ? EdgeInsets() : nil)
                        .listRowBackground(Color.clear)
                }
                Section {
                    NextSessionCard(
                        routine: nextRoutine,
                        lastRun: nextRoutine.flatMap { routine in runs.last { $0.routineID == routine.id && $0.score != nil } },
                        onStart: { openedRoutine = nextRoutine },
                        onSwitch: { choosingRoutine = true })
                    Button {
                        showYardages = true
                    } label: {
                        YardagesCard()
                    }
                    .buttonStyle(.plain)
                }
                .listRowInsets(EdgeInsets(top: 5, leading: 0, bottom: 5, trailing: 0))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                if sessions.isEmpty {
                    Section("Sessions") {
                        NoDataHint(trackMan: "No practice sessions yet. Hit some balls on TrackMan, then pull down to refresh.",
                                   files: "No practice sessions yet. Import a CSV of your shots to see them here.")
                    }
                } else {
                    Section {
                        StarFilterPicker(starredOnly: $starredOnly)
                    }
                    if months.isEmpty {
                        Text("No starred sessions yet. Swipe right on a session, or open it and tap the star.")
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(months) { group in
                    Section {
                        ForEach(group.sessions) { session in
                            NavigationLink(value: PracticeSessionRoute(activityID: session.id)) {
                                PracticeSessionRow(session: session, run: gradedRuns[session.id],
                                                   isStarred: starred.contains(session.id))
                            }
                            .starSwipe(session.id, isStarred: starred.contains(session.id))
                        }
                    } header: {
                        HStack(alignment: .firstTextBaseline) {
                            Text(group.month.formatted(.dateTime.month(.wide).year()))
                            Spacer()
                            if group.id == months.first?.id {
                                Button {
                                    showAnalyze = true
                                } label: {
                                    Label("Compare", systemImage: "sparkle.magnifyingglass")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Theme.pine)
                                }
                                .buttonStyle(.borderless)
                                .textCase(nil)
                                .accessibilityHint("Study path, speed, strike or ball flight across sessions")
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
            .navigationDestination(item: $openedRoutine) { routine in
                RoutineDetailView(routine: routine)
            }
            .navigationDestination(isPresented: $showYardages) {
                ClubsView()
            }
            .refreshesFromTrackMan()
            .navigationTitle("Practice")
            .settingsButton()
            .tabRoot()
            .sheet(isPresented: $choosingRoutine) {
                NavigationStack {
                    RoutinesView(pickedID: nextRoutine?.id) { routine in
                        nextRoutineID = routine.id.uuidString
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { choosingRoutine = false }
                        }
                    }
                }
                .themed()
            }
            .fullScreenCover(isPresented: $showAnalyze) {
                DeepDiveFlow()
                    .themed()
            }
        }
    }
}

/// One session in the Practice list: date, kind, shots, and the routine
/// and grade if one was graded from it.
struct PracticeSessionRow: View {
    let session: StoredActivity
    var run: StoredRoutineRun?
    var isStarred = false

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text("\(ActivityKind.practice.glyph) \(session.date.formatted(.dateTime.weekday(.abbreviated).month().day()))")
                        .foregroundStyle(Theme.ink)
                    if isStarred { StarMark() }
                }
                Text("\(session.label) · \(session.date.formatted(.dateTime.hour().minute()))")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(session.strokeCount ?? 0) shots").monospacedDigit().foregroundStyle(.secondary)
                if let run, let score = Format.percent(run.score) {
                    Text("\(run.routineName) \(score)")
                        .font(.caption.weight(.bold))
                        .lineLimit(1)
                        .foregroundStyle(Theme.pine)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Theme.pine.opacity(0.12), in: Capsule())
                }
            }
        }
    }
}
