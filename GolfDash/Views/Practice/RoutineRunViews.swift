import Charts
import SwiftData
import SwiftUI
import TrackManKit

/// One routine: grade a session against it, its score over time, its
/// drills and every past run.
struct RoutineDetailView: View {
    let routine: StoredRoutine
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var runs: [StoredRoutineRun]
    @State private var attaching = false
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var opened: StoredRoutineRun?

    init(routine: StoredRoutine) {
        self.routine = routine
        let id = routine.id
        _runs = Query(filter: #Predicate<StoredRoutineRun> { $0.routineID == id },
                      sort: \StoredRoutineRun.sessionDate, order: .reverse)
    }

    private var trend: RoutineTrend { RoutineTrend(points: runs.compactMap(\.point)) }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Button {
                    attaching = true
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "checklist.checked")
                            .font(.title2)
                            .foregroundStyle(Theme.flag)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Grade a session").font(.headline).foregroundStyle(.white)
                            Text("Attach a synced practice session").font(.subheadline).foregroundStyle(.white.opacity(0.8))
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.white.opacity(0.7))
                    }
                    .padding()
                    .background(Theme.roundHeader, in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)

                if !trend.points.isEmpty {
                    RoutineTrendCard(trend: trend)
                }

                DashboardCard(title: "Drills", subtitle: "Hit them in this order", headline: nil, showsChevron: false) {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(routine.drills.enumerated()), id: \.element.id) { index, drill in
                            DrillRow(number: index + 1, drill: drill)
                            if !drill.notes.isEmpty {
                                Text(drill.notes).font(.footnote).foregroundStyle(.secondary).padding(.leading, 36)
                            }
                        }
                    }
                }

                if !runs.isEmpty {
                    SectionTitle("Runs")
                    ForEach(runs) { run in
                        NavigationLink {
                            RunResultView(run: run)
                        } label: {
                            RunRow(run: run)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding()
        }
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle(routine.name)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { editing = true } label: { Label("Edit routine", systemImage: "pencil") }
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Delete routine", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("More")
            }
        }
        .sheet(isPresented: $editing) {
            RoutineEditorView(routine: routine).themed()
        }
        .sheet(isPresented: $attaching) {
            AttachSessionView(routine: routine) { activity in
                let run = StoredRoutineRun(routine: routine, activity: activity)
                context.insert(run)
                try? context.save()
                opened = run
            }
            .themed()
        }
        .navigationDestination(item: $opened) { run in
            RunResultView(run: run)
        }
        .confirmationDialog("Delete \(routine.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete routine and its runs", role: .destructive) {
                // Leave the page before deleting, so it never draws a
                // deleted routine.
                let doomed = runs
                dismiss()
                Task {
                    try? await Task.sleep(for: .milliseconds(500))
                    for run in doomed { context.delete(run) }
                    context.delete(routine)
                    try? context.save()
                }
            }
        } message: {
            Text("Your TrackMan sessions stay. Only the routine and its grades are removed.")
        }
    }
}

private struct RunRow: View {
    let run: StoredRoutineRun

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(run.sessionDate, format: .dateTime.weekday().month().day())
                    .font(.headline).foregroundStyle(Theme.ink)
                Text(run.coachNote?.headline ?? run.sessionDate.formatted(.dateTime.hour().minute()))
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text(Format.percent(run.score) ?? "–")
                .font(Theme.score(.title2)).foregroundStyle(Theme.pine)
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
        }
        .padding()
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: Theme.ink.opacity(0.06), radius: 1, y: 1)
    }
}

/// Score per run over time, with best, recent average and per-drill change.
struct RoutineTrendCard: View {
    let trend: RoutineTrend

    private var subtitle: String {
        guard let change = trend.change else { return "One run so far" }
        let points = Int((change * 100).rounded())
        if points == 0 { return "Same as last time" }
        return "\(points > 0 ? "Up" : "Down") \(abs(points)) points on last time"
    }

    var body: some View {
        DashboardCard(title: "Score over time", subtitle: subtitle,
                      headline: Format.percent(trend.latest?.score), showsChevron: false) {
            if trend.points.count > 1 {
                Chart(trend.points) { point in
                    LineMark(x: .value("Date", point.date), y: .value("Score", point.score * 100))
                        .foregroundStyle(Theme.pine)
                    PointMark(x: .value("Date", point.date), y: .value("Score", point.score * 100))
                        .foregroundStyle(point.id == trend.latest?.id ? Theme.flag : Theme.pine)
                }
                .chartYScale(domain: 0...100)
                .chartYAxis {
                    AxisMarks(values: [0, 25, 50, 75, 100]) { value in
                        AxisGridLine()
                        AxisValueLabel { Text("\(Int(value.as(Double.self) ?? 0))%") }
                    }
                }
                .frame(height: 160)
            }
            HStack {
                mini("Best", Format.percent(trend.best?.score))
                mini("Last 5 avg", Format.percent(trend.recentAverage()))
                mini("Runs", "\(trend.points.count)")
            }
            let changes = trend.drillChanges
            if !changes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(changes) { change in
                        HStack {
                            Text(change.name).font(.footnote).foregroundStyle(Theme.ink)
                            Spacer()
                            Text("\(Format.percent(change.first) ?? "–") → \(Format.percent(change.latest) ?? "–")")
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(change.latest >= change.first ? Theme.pine : Color.secondary)
                        }
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    private func mini(_ label: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption.weight(.semibold)).textCase(.uppercase).foregroundStyle(.secondary)
            Text(value ?? "–").font(Theme.score(.headline)).foregroundStyle(Theme.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Pick the practice session to grade, newest first. Sessions that have
/// every club the routine needs are marked.
struct AttachSessionView: View {
    let routine: StoredRoutine
    let onPick: (StoredActivity) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<StoredActivity> { $0.roundID == nil }, sort: \StoredActivity.date, order: .reverse) private var activities: [StoredActivity]
    /// Shot count per club, per session, for the sessions listed.
    @State private var clubsBySession: [String: [String: Int]] = [:]

    private static let shown = 40

    private var sessions: [StoredActivity] {
        Array(activities.filter { $0.shotsFetched && ($0.strokeCount ?? 0) > 0 && Metrics.isFullSwing(typename: $0.typename, kind: $0.kind) }
            .prefix(Self.shown))
    }

    private var neededClubs: [String] {
        var seen: [String] = []
        for drill in routine.drills where !seen.contains(drill.club) { seen.append(drill.club) }
        return seen
    }

    var body: some View {
        NavigationStack {
            List {
                if sessions.isEmpty {
                    Text("No practice sessions with shots yet. Pull down to refresh after your session syncs.")
                        .foregroundStyle(.secondary)
                }
                Section {
                    ForEach(sessions) { session in
                        Button {
                            onPick(session)
                            dismiss()
                        } label: {
                            row(session)
                        }
                    }
                } footer: {
                    Text("Shows your last \(Self.shown) practice sessions. Shots are matched to drills automatically; you can fix them afterwards.")
                }
            }
            .refreshesFromTrackMan()
            .navigationTitle("Attach a session")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task { loadClubs() }
        }
    }

    private func row(_ session: StoredActivity) -> some View {
        let clubs = clubsBySession[session.id] ?? [:]
        let missing = neededClubs.filter { clubs[$0] == nil }
        return HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(session.date, format: .dateTime.weekday().month().day().hour().minute())
                    .foregroundStyle(Theme.ink)
                if clubs.isEmpty {
                    Text(session.label).font(.footnote).foregroundStyle(.secondary)
                } else if missing.isEmpty {
                    Label("Has every club in the routine", systemImage: "checkmark.seal.fill")
                        .font(.footnote).foregroundStyle(Theme.pine)
                } else {
                    Text("No \(missing.map(ClubMetrics.label).joined(separator: ", "))")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text("\(session.strokeCount ?? 0) shots").monospacedDigit().foregroundStyle(.secondary)
        }
    }

    private func loadClubs() {
        let ids = sessions.map(\.id)
        var descriptor = FetchDescriptor<StoredShot>(predicate: #Predicate<StoredShot> { ids.contains($0.activityID) })
        descriptor.propertiesToFetch = [\.activityID, \.club]
        let shots = (try? context.fetch(descriptor)) ?? []
        var result: [String: [String: Int]] = [:]
        for shot in shots { result[shot.activityID, default: [:]][shot.club, default: 0] += 1 }
        clubsBySession = result
    }
}

/// Pick the routine to grade a session against, from the session's page.
struct RoutinePickerView: View {
    let onPick: (StoredRoutine) -> Void
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \StoredRoutine.createdAt) private var routines: [StoredRoutine]

    var body: some View {
        NavigationStack {
            List {
                if routines.isEmpty {
                    Text("No routines yet. Add one from Practice, Routines, then grade this session against it.")
                        .foregroundStyle(.secondary)
                }
                ForEach(routines) { routine in
                    Button {
                        onPick(routine)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(routine.name).foregroundStyle(Theme.ink)
                            Text(routine.drills.map(\.summary).joined(separator: ", "))
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Grade against a routine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

/// The grade for one run: overall score, each drill's hit rate and misses,
/// the coach's note, and a way to fix which shots went to which drill.
struct RunResultView: View {
    let run: StoredRoutineRun
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var shots: [StoredShot]
    @Query private var siblings: [StoredRoutineRun]
    @State private var confirmDelete = false

    init(run: StoredRoutineRun) {
        self.run = run
        let activityID = run.activityID
        let routineID = run.routineID
        _shots = Query(filter: #Predicate<StoredShot> { $0.activityID == activityID })
        _siblings = Query(filter: #Predicate<StoredRoutineRun> { $0.routineID == routineID },
                          sort: \StoredRoutineRun.sessionDate)
    }

    private var ordered: [StoredShot] { shots.inHitOrder }
    private var evaluation: RoutineEvaluation { run.evaluate(shots: ordered) }

    var body: some View {
        let evaluation = self.evaluation
        ScrollView {
            VStack(spacing: 14) {
                if shots.isEmpty {
                    DashboardCard(title: "Shots not on this phone",
                                  subtitle: "Pull down to download this session's shots.",
                                  headline: nil, showsChevron: false) { EmptyView() }
                } else {
                    ScoreHero(run: run, evaluation: evaluation)
                    ForEach(evaluation.drills) { result in
                        DrillResultCard(result: result)
                    }
                    NavigationLink {
                        ShotAssignmentView(run: run, shots: ordered)
                    } label: {
                        DashboardCard(title: "Fix shot matching",
                                      subtitle: evaluation.unassignedShots > 0
                                        ? "\(evaluation.unassignedShots) shots counted as warm-up or outside the drills"
                                        : "Move a shot to another drill, or leave it out",
                                      headline: nil) { EmptyView() }
                    }
                    .buttonStyle(.plain)
                    CoachNoteCard(run: run, evaluation: evaluation, history: history)
                }
            }
            .padding()
        }
        .background(Theme.ground.ignoresSafeArea())
        .refreshesFromTrackMan()
        .navigationTitle(run.routineName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Delete this run", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("More")
            }
        }
        .confirmationDialog("Delete this run?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete run", role: .destructive) {
                dismiss()
                Task {
                    try? await Task.sleep(for: .milliseconds(500))
                    context.delete(run)
                    try? context.save()
                }
            }
        }
        // Keep the stored score in step, for trends and the routine list.
        .task(id: "\(shots.count)-\(run.overridesData?.hashValue ?? 0)") {
            guard !shots.isEmpty else { return }
            let latest = run.evaluate(shots: ordered)
            if run.score != latest.score || run.drillRatesData == nil {
                run.record(latest)
                try? context.save()
            }
        }
    }

    /// Earlier runs' scores, for the coach.
    private var history: String {
        siblings.filter { $0.id != run.id && $0.sessionDate < run.sessionDate }
            .suffix(5)
            .compactMap { other in
                Format.percent(other.score).map { "\(other.sessionDate.formatted(.dateTime.month().day())) \($0)" }
            }
            .joined(separator: ", ")
    }
}

private struct ScoreHero: View {
    let run: StoredRoutineRun
    let evaluation: RoutineEvaluation

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(run.sessionDate, format: .dateTime.weekday(.wide).month().day().hour().minute())
                .font(.subheadline).foregroundStyle(.white.opacity(0.8))
            HStack(alignment: .firstTextBaseline) {
                Text(Format.percent(evaluation.score) ?? "–")
                    .font(Theme.score(.largeTitle))
                    .foregroundStyle(.white)
                Text("score").font(.headline).foregroundStyle(Theme.flag)
                Spacer()
            }
            Text("\(evaluation.totalHits) of \(evaluation.totalGraded) graded shots on target, each drill counted equally")
                .font(.footnote).foregroundStyle(.white.opacity(0.85))
            if let weakest = evaluation.weakest, evaluation.drills.count > 1, (weakest.hitRate ?? 1) < 1 {
                Text("Work on: \(weakest.drill.name)")
                    .font(.footnote.weight(.semibold)).foregroundStyle(Theme.flag)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Theme.roundHeader, in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct DrillResultCard: View {
    let result: DrillResult

    var body: some View {
        DashboardCard(title: "\(result.index + 1). \(result.drill.name)",
                      subtitle: "\(result.drill.summary) · \(result.hits) of \(result.graded) hit",
                      headline: Format.percent(result.hitRate), showsChevron: false) {
            VStack(alignment: .leading, spacing: 8) {
                ShotDots(outcomes: result.shotOutcomes, planned: result.drill.shotCount)
                ForEach(Array(result.targets.enumerated()), id: \.offset) { _, target in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(target.target.label).font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text(targetLine(target)).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if result.missingShots > 0 {
                    Label("\(result.missingShots) of \(result.drill.shotCount) balls not found in the session",
                          systemImage: "exclamationmark.circle")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func targetLine(_ target: TargetResult) -> String {
        guard target.measured > 0 else { return "Not measured on these shots" }
        var parts: [String] = []
        if let average = target.average { parts.append("Average \(target.target.metric.format(average))") }
        parts.append("\(target.hits) of \(target.measured) in")
        if let misses = target.missSummary { parts.append(misses) }
        return parts.joined(separator: " · ")
    }
}

/// One dot per planned ball: filled for a hit, soft for a miss, dashed for
/// a shot that couldn't be graded, empty for a ball not hit.
private struct ShotDots: View {
    let outcomes: [Bool?]
    let planned: Int

    var body: some View {
        let count = max(outcomes.count, planned)
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(18), spacing: 6), count: 10), alignment: .leading, spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                dot(index < outcomes.count ? .some(outcomes[index]) : nil)
                    .frame(width: 16, height: 16)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(outcomes.filter { $0 == true }.count) hits, \(outcomes.filter { $0 == false }.count) misses")
    }

    @ViewBuilder
    private func dot(_ outcome: Bool??) -> some View {
        switch outcome {
        case .some(.some(true)):
            Circle().fill(Theme.pine)
        case .some(.some(false)):
            Circle().fill(Theme.fairway.opacity(0.6)).overlay(Circle().strokeBorder(Theme.flag, lineWidth: 1.5))
        case .some(.none):
            Circle().strokeBorder(Color.secondary, style: StrokeStyle(lineWidth: 1.5, dash: [2, 2]))
        case .none:
            Circle().strokeBorder(Color.secondary.opacity(0.4), lineWidth: 1)
        }
    }
}

/// The coach's short note on the run, written on the phone by Apple
/// Intelligence from the grader's numbers, and saved with the run.
private struct CoachNoteCard: View {
    let run: StoredRoutineRun
    let evaluation: RoutineEvaluation
    let history: String
    @Environment(\.modelContext) private var context
    @State private var writing = false
    @State private var error: String?

    var body: some View {
        DashboardCard(title: "Coach's note", subtitle: "Written on your iPhone by Apple Intelligence", headline: nil, showsChevron: false) {
            if let note = run.coachNote {
                AIText(headline: note.headline, text: note.summary, tips: note.tips)
                Button("Write it again") { Task { await write() } }
                    .buttonStyle(.borderless)
                    .font(.footnote)
                    .disabled(writing)
            } else if writing {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Reading your drills…").font(.subheadline).foregroundStyle(.secondary)
                }
            } else {
                switch OnDeviceAI.status {
                case .available:
                    if let error { Text(error).font(.footnote).foregroundStyle(.secondary) }
                    Button {
                        Task { await write() }
                    } label: {
                        Label("Write a note", systemImage: "sparkles")
                    }
                    .buttonStyle(.bordered)
                case .unavailable(let reason):
                    Text(reason).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func write() async {
        writing = true
        error = nil
        defer { writing = false }
        do {
            let writeup = try await OnDeviceAI.routineNote(routine: run.routineName, facts: evaluation.facts, history: history)
            run.coachNote = CoachNote(headline: writeup.headline, summary: writeup.summary, tips: writeup.tips)
            try? context.save()
        } catch {
            self.error = "Couldn't write a note: \(error.localizedDescription)"
        }
    }
}

/// Every shot in the session in the order hit, with the drill it counts
/// for. Change any of them; "Reset" goes back to the automatic match.
struct ShotAssignmentView: View {
    let run: StoredRoutineRun
    let shots: [StoredShot]
    @Environment(\.modelContext) private var context

    var body: some View {
        let drills = run.drills
        let auto = DrillMatcher.match(drills: drills, clubs: shots.map(\.club))
        let assignment = run.assignment(for: shots)
        let overrides = run.overrides
        List {
            Section {
                ForEach(Array(shots.enumerated()), id: \.element.id) { index, shot in
                    ShotAssignmentRow(
                        number: index + 1, shot: shot, drills: drills,
                        assigned: assignment[index], isFixed: overrides[shot.id] != nil
                    ) { choice in
                        set(shot: shot, to: choice, auto: auto[index])
                    }
                }
            } footer: {
                Text("Matched in drill order by club. Extra shots before a drill count as warm-up.")
            }
        }
        .navigationTitle("Shot matching")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Reset") {
                    run.overrides = [:]
                    try? context.save()
                }
                .disabled(overrides.isEmpty)
            }
        }
    }

    private func set(shot: StoredShot, to choice: Int?, auto: Int?) {
        var overrides = run.overrides
        if choice == auto {
            overrides[shot.id] = nil
        } else {
            overrides[shot.id] = choice ?? -1
        }
        run.overrides = overrides
        try? context.save()
    }
}

private struct ShotAssignmentRow: View {
    let number: Int
    let shot: StoredShot
    let drills: [Drill]
    let assigned: Int?
    let isFixed: Bool
    let onChoose: (Int?) -> Void

    /// The numbers the assigned drill is graded on, or carry and side.
    private var readout: String {
        let record = shot.record
        let metrics: [ShotMetric] = assigned.flatMap { drills.indices.contains($0) ? drills[$0].targets.map(\.metric) : nil }
            ?? [.carry, .carrySide]
        let parts = metrics.compactMap { metric in record.value(metric).map { "\(metric.label) \(metric.format($0))" } }
        return parts.isEmpty ? "Not measured" : parts.joined(separator: " · ")
    }

    private var outcome: Bool? {
        guard let assigned, drills.indices.contains(assigned) else { return nil }
        let measured = drills[assigned].targets.compactMap { $0.outcome(shot.record) }
        return measured.isEmpty ? nil : measured.allSatisfy { $0 == .hit }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("\(number)")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 26, alignment: .trailing)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(ClubMetrics.label(shot.club)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    if let outcome {
                        Image(systemName: outcome ? "checkmark.circle.fill" : "xmark.circle")
                            .font(.caption)
                            .foregroundStyle(outcome ? Theme.pine : Color.secondary)
                    }
                }
                Text(readout).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            Menu {
                ForEach(Array(drills.enumerated()), id: \.offset) { index, drill in
                    Button {
                        onChoose(index)
                    } label: {
                        if assigned == index {
                            Label("\(index + 1). \(drill.name)", systemImage: "checkmark")
                        } else {
                            Text("\(index + 1). \(drill.name)")
                        }
                    }
                }
                Divider()
                Button {
                    onChoose(nil)
                } label: {
                    if assigned == nil {
                        Label("Not in a drill", systemImage: "checkmark")
                    } else {
                        Text("Not in a drill")
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(assigned.map { "Drill \($0 + 1)" } ?? "Warm-up")
                    if isFixed { Image(systemName: "pencil").font(.caption2) }
                }
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .foregroundStyle(assigned == nil ? Color.secondary : Theme.pine)
                .background((assigned == nil ? Color.secondary : Theme.pine).opacity(0.12), in: Capsule())
            }
        }
    }
}
