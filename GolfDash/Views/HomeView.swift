import SwiftData
import SwiftUI
import TrackManKit

/// The landing tab, "today": this month's numbers, the calendar, your
/// latest session and round, and one thing to work on next.
struct HomeView: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.modelContext) private var context
    @ObservedObject var sync: SyncService
    @Query(sort: \StoredRound.date) private var allRounds: [StoredRound]
    private var rounds: [StoredRound] { allRounds.filter(\.isFinished) }
    @Query(filter: #Predicate<StoredActivity> { $0.roundID == nil }, sort: \StoredActivity.date) private var activities: [StoredActivity]
    @Query(sort: \StoredRoutine.createdAt) private var routines: [StoredRoutine]
    @Query(sort: \StoredRoutineRun.sessionDate) private var runs: [StoredRoutineRun]
    @State private var month = Date()
    /// The month has been set from the golf on the phone once.
    @State private var openedMonth = false
    /// Whose game strokes gained is measured against, from Settings.
    @AppStorage(StrokesBaselineLevel.storageKey) private var baseline: StrokesBaselineLevel = .tour

    @Query(sort: \StoredHandicap.date) private var handicapHistory: [StoredHandicap]

    /// Strokes gained over the last 5 rounds, for the focus card.
    private var focusReport: StrokesReport {
        let last5 = RoundWindow.last5.select(rounds, date: \.date)
        return StrokesGained.analyze(last5.map(\.holes), against: baseline,
                                     courses: last5.courseDifficulties(history: handicapHistory))
    }

    private var samples: [ActivitySample] { activities.map(\.sample) }
    /// The month picked on the calendar; the tiles above it follow it.
    private var shownMonth: DateInterval? { HomeMetrics.month(containing: month) }
    private var isCurrentMonth: Bool { Calendar.current.isDate(month, equalTo: Date(), toGranularity: .month) }
    /// "this month", or "in Oct" for an earlier month.
    private var monthPhrase: String {
        isCurrentMonth ? "this month" : "in \(month.formatted(.dateTime.month(.abbreviated)))"
    }

    private var practiceSwingsInMonth: Int {
        HomeMetrics.totalSwings(samples, from: shownMonth?.start, to: shownMonth?.end)
    }

    /// Swings on the course, unfinished rounds included, putts left out.
    private var roundSwingsInMonth: Int {
        guard let shownMonth else { return 0 }
        return HomeMetrics.totalSwings(allRounds.filter { shownMonth.contains($0.date) }.compactMap(\.swingSample),
                                       from: shownMonth.start, to: shownMonth.end)
    }

    private var practiceDaysInMonth: Int {
        HomeMetrics.monthLog(containing: month, activities: samples, roundDates: []).filter { $0.sessions > 0 }.count
    }

    private func swingsDetail(practice: Int, rounds: Int) -> String {
        if rounds > 0 { return "\(practice.formatted()) practice, \(rounds.formatted()) in rounds" }
        return "\(practiceDaysInMonth) practice \(practiceDaysInMonth == 1 ? "day" : "days")"
    }

    private var activeDays: Set<Date> {
        Set(samples.filter { ($0.strokeCount ?? 0) > 0 }.map { Calendar.current.startOfDay(for: $0.date) })
            .union(rounds.map { Calendar.current.startOfDay(for: $0.date) })
    }

    /// This month: the current streak. An earlier month: its longest run.
    private var streak: Int {
        guard !isCurrentMonth, let shownMonth else { return HomeMetrics.streak(activeDays: activeDays, today: Date()) }
        return HomeMetrics.longestStreak(activeDays: activeDays.filter { shownMonth.contains($0) && $0 < shownMonth.end })
    }

    private var roundsInMonth: Int {
        guard let shownMonth else { return 0 }
        return rounds.filter { shownMonth.contains($0.date) && $0.date < shownMonth.end }.count
    }

    /// The most recent round that recorded a course handicap.
    private var handicapRound: StoredRound? { rounds.last { $0.courseHandicap != nil } }

    /// The newest practice session with swings.
    private var latestSession: StoredActivity? { activities.last { ($0.strokeCount ?? 0) > 0 } }

    @ViewBuilder private var handicapTile: some View {
        if !isCurrentMonth, let shownMonth {
            // An earlier month: the handicap as it stood when the month ended.
            if let entry = handicapHistory.last(where: { $0.date < shownMonth.end }) {
                StatTile(label: "Handicap", value: Format.handicap(entry.value),
                         detail: "End of \(month.formatted(.dateTime.month(.wide)))", linked: true)
            } else {
                StatTile(label: "Handicap", value: "–", detail: "No history for \(month.formatted(.dateTime.month(.wide)))", linked: true)
            }
        } else if let hcp = sync.handicap {
            StatTile(label: "Handicap", value: Format.handicap(hcp), detail: session.handicapSource, linked: true)
        } else if let round = handicapRound, let course = round.courseHandicap {
            StatTile(label: "Handicap", value: Format.handicap(course),
                     detail: "Course hcp, \(round.date.formatted(.dateTime.month().day()))", linked: true)
        } else {
            StatTile(label: "Handicap", value: "–", detail: session.usesFiles ? "Not in your files" : "Not set in TrackMan", linked: true)
        }
    }

    /// Syncing with TrackMan and nothing has arrived: a page of zeros would
    /// look broken.
    private var awaitsFirstSync: Bool {
        !session.isDemo && !session.usesFiles && allRounds.isEmpty && activities.isEmpty
    }

    /// Files often end in an earlier month, and sample data does on the 1st,
    /// so Home opens on the latest month with golf in it instead of on zeros.
    private func showLatestMonth() {
        guard session.usesFiles || session.isDemo,
              let latest = (rounds.map(\.date) + samples.filter { ($0.strokeCount ?? 0) > 0 }.map(\.date)).max() else { return }
        month = min(latest, Date())
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if awaitsFirstSync {
                        FirstSyncCard(sync: sync)
                    } else {
                        dashboard
                    }
                }
                .padding()
            }
            .background(Theme.ground.ignoresSafeArea())
            .navigationDestination(for: CalendarDayRoute.self) { route in
                DayDetailView(day: route.day)
            }
            .navigationDestination(for: PracticeSessionRoute.self) { route in
                PracticeSessionPage(activityID: route.activityID)
            }
            .navigationDestination(for: ChallengeRoute.self) { ChallengeDetailView(id: $0.id) }
            .navigationTitle(session.displayName.map { "Hi, \($0)" } ?? "Home")
            .modifier(HomeMasthead())
            .refreshable { await sync.sync(session: session, context: context) }
            .settingsButton()
            .tabRoot()
            .onAppear {
                guard !openedMonth else { return }
                openedMonth = true
                showLatestMonth()
            }
            .onChange(of: sync.lastSynced) { showLatestMonth() }
        }
    }

    @ViewBuilder private var dashboard: some View {
        SyncStatusView(sync: sync)
        HomeChallengeCard()
        let practiceSwings = practiceSwingsInMonth
        let roundSwings = roundSwingsInMonth
        // Tiles with a chevron open a page; the others are just numbers.
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            NavigationLink {
                PracticeDetailView()
            } label: {
                StatTile(label: "Swings \(monthPhrase)", value: (practiceSwings + roundSwings).formatted(),
                         detail: swingsDetail(practice: practiceSwings, rounds: roundSwings), linked: true)
            }
            NavigationLink {
                HandicapDetailView(sync: sync)
            } label: {
                handicapTile
            }
            StatTile(label: isCurrentMonth ? "Streak" : "Longest streak", value: "\(streak) \(streak == 1 ? "day" : "days")",
                     detail: isCurrentMonth ? (session.usesFiles || session.isDemo ? "Days in a row" : "Days in a row on TrackMan") : "Days in a row \(monthPhrase)")
            StatTile(label: "Rounds \(monthPhrase)", value: "\(roundsInMonth)",
                     detail: "\(rounds.count) all time")
        }
        .buttonStyle(.plain)
        if session.isDemo {
            SampleTipsCard(latestRound: rounds.last)
        }
        if session.usesFiles && rounds.isEmpty && activities.isEmpty {
            DashboardCard(title: "Add your data", subtitle: "Practice shots, rounds or handicaps",
                          headline: nil, showsChevron: false) {
                NoDataHint(trackMan: "", files: "Import CSV files or type in a round to fill your dashboards.", offersRound: true)
            }
        }
        MonthCalendarCard(month: $month, activities: samples, roundDates: rounds.map(\.date))
        if let latestSession {
            NavigationLink(value: PracticeSessionRoute(activityID: latestSession.id)) {
                LatestSessionCard(session: latestSession,
                                  score: runs.last { $0.activityID == latestSession.id && $0.score != nil }?.score)
            }
            .buttonStyle(.plain)
        }
        if let latest = rounds.last {
            NavigationLink {
                RoundDetailView(round: latest)
            } label: {
                LatestRoundCard(round: latest)
            }
            .buttonStyle(.plain)
        }
        FocusCard(report: focusReport,
                  routines: routines)
    }
}

/// Home's latest practice session: when, what kind, how many shots, and its
/// routine grade if it has one.
struct LatestSessionCard: View {
    let session: StoredActivity
    var score: Double?

    var body: some View {
        DashboardCard(
            title: "Latest session",
            subtitle: [session.label,
                       session.date.formatted(.dateTime.weekday(.abbreviated).month().day())].joined(separator: " · "),
            headline: "\(session.strokeCount ?? 0)",
            kind: .practice
        ) {
            HStack {
                Text("shots").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let score, let text = Format.percent(score) {
                    Label("Routine grade \(text)", systemImage: "checklist.checked")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.pine)
                }
            }
        }
    }
}

/// What to work on next: the part of the game costing the most strokes in
/// the last five rounds, and a ready-made routine that trains it.
struct FocusCard: View {
    let report: StrokesReport
    let routines: [StoredRoutine]
    @AppStorage(StrokesDisplay.storageKey) private var display: StrokesDisplay = .strokesGained

    /// The ready-made routine for each part of the game; putting has none,
    /// because TrackMan doesn't measure it on the range.
    private func templateID(for category: StrokeCategory) -> String? {
        switch category {
        case .driving: return "ball-striking"
        case .approach: return "full-bag"
        case .shortGame: return "wedge-ladder"
        case .putting: return nil
        }
    }

    /// The biggest leak, read the way strokes gained pages are showing it.
    private var focus: StrokeCategory? {
        display == .handicap ? report.handicaps.weakest?.category : report.weakest?.category
    }

    private func amount(_ category: StrokeCategory) -> String {
        if display == .handicap, let handicap = report.handicaps.handicap(category) {
            let overall = report.handicaps.total.map { ", against \(handicapText($0)) overall" } ?? ""
            return "Plays to about \(handicapWithArticle(handicap)) handicap\(overall)."
        }
        guard let gain = report.categories.first(where: { $0.category == category }) else { return "" }
        let strokes = report.holes < 18
            ? "\(TrendFormat.signed(gain.strokes)) strokes over \(report.holes) holes"
            : "\(TrendFormat.signed(gain.per18)) strokes per 18"
        return "\(strokes) against \(report.baseline.phrase)."
    }

    var body: some View {
        if let weakest = focus, report.holes > 0 {
            let template = templateID(for: weakest).flatMap { id in DrillLibrary.routines.first { $0.id == id } }
            DashboardCard(title: "Focus next", subtitle: "Your biggest leak in the last 5 rounds",
                          headline: weakest.title, showsChevron: false) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("\(amount(weakest)) \(weakest.blurb).")
                        .font(.subheadline)
                        .foregroundStyle(Theme.ink)
                    if let template {
                        NavigationLink {
                            if let mine = routines.first(where: { $0.name == template.name }) {
                                RoutineDetailView(routine: mine)
                            } else {
                                RoutinesView()
                            }
                        } label: {
                            Label("Practice it: \(template.name)", systemImage: "checklist.checked")
                                .font(.subheadline.weight(.semibold))
                        }
                    } else {
                        Text("TrackMan doesn't measure putting on the range, so this one is for the practice green.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    NavigationLink {
                        StrokesDetailView()
                    } label: {
                        Label("Where you lose strokes", systemImage: "chart.bar.xaxis")
                            .font(.subheadline.weight(.semibold))
                    }
                }
                .tint(Theme.pine)
            }
        }
    }
}

/// Opens one calendar day. Registered on Home's navigation stack.
struct CalendarDayRoute: Hashable {
    let day: Date
}

/// Opens one practice session's shots, by activity id. Registered on
/// Home's navigation stack, which is where the day page lives.
struct PracticeSessionRoute: Hashable {
    let activityID: String
}

/// A month grid. Practice days fill green, darker with more swings; round
/// days get a flag-yellow ring.
struct MonthCalendarCard: View {
    @Binding var month: Date
    let activities: [ActivitySample]
    let roundDates: [Date]

    private let calendar = Calendar.current
    private var log: [DayLog] { HomeMetrics.monthLog(containing: month, activities: activities, roundDates: roundDates) }
    private var isCurrentMonth: Bool { calendar.isDate(month, equalTo: Date(), toGranularity: .month) }

    /// Blank cells before the 1st so it lands under its weekday.
    private var leadingBlanks: Int {
        guard let first = log.first?.day else { return 0 }
        return (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
    }

    /// The weekday letters, then blanks up to the 1st. One ForEach with
    /// string ids: the grid flattens its ForEach loops into one list, and the
    /// old separate loops both used 0, 1, 2… ("ID used by multiple child
    /// views"), which broke the grid and crashed opening a day's session.
    private struct HeaderCell: Identifiable {
        let id: String
        let symbol: String?
    }

    private var headerCells: [HeaderCell] {
        weekdaySymbols.enumerated().map { HeaderCell(id: "weekday-\($0.offset)", symbol: $0.element) }
            + (0..<leadingBlanks).map { HeaderCell(id: "blank-\($0)", symbol: nil) }
    }

    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let start = calendar.firstWeekday - 1
        return Array(symbols[start...] + symbols[..<start])
    }

    var body: some View {
        let maxSwings = max(log.map(\.swings).max() ?? 0, 1)
        let active = log.filter(\.isActive).count
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(month, format: .dateTime.month(.wide).year()).font(.headline).foregroundStyle(Theme.ink)
                    Text("\(active) active \(active == 1 ? "day" : "days")").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel("Previous month")
                Button { shift(1) } label: { Image(systemName: "chevron.right") }
                    .disabled(isCurrentMonth)
                    .accessibilityLabel("Next month")
            }
            .buttonStyle(.borderless)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(headerCells) { cell in
                    if let symbol = cell.symbol {
                        Text(symbol).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    } else {
                        Color.clear.frame(height: 34)
                    }
                }
                ForEach(log) { day in
                    let cell = DayCell(day: day, intensity: Double(day.swings) / Double(maxSwings),
                                       isToday: calendar.isDateInToday(day.day))
                    if day.isActive {
                        // A value link: HomeView owns the destination, so the
                        // day page doesn't belong to a cell of this lazy grid.
                        NavigationLink(value: CalendarDayRoute(day: day.day)) {
                            cell
                        }
                        .buttonStyle(.plain)
                    } else {
                        cell
                    }
                }
            }
            HStack(spacing: 14) {
                Legend(color: Theme.fairway, text: "Practice")
                Legend(color: Theme.flag, text: "Round", ring: true)
                Spacer()
                Text("Tap a day for details")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding()
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: Theme.ink.opacity(0.06), radius: 1, y: 1)
    }

    private func shift(_ months: Int) {
        if let next = calendar.date(byAdding: .month, value: months, to: month) { month = next }
    }

    private struct DayCell: View {
        let day: DayLog
        let intensity: Double
        let isToday: Bool

        var body: some View {
            let practiced = day.sessions > 0
            Text(day.day, format: .dateTime.day())
                .font(.footnote.weight(practiced ? .bold : .regular))
                .monospacedDigit()
                .foregroundStyle(practiced && intensity > 0.45 ? Color.white : Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(practiced ? Theme.pine.opacity(0.25 + 0.75 * intensity) : Color.clear)
                }
                .overlay {
                    if day.rounds > 0 {
                        RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.flag, lineWidth: 2.5)
                    } else if isToday {
                        RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.ink.opacity(0.3), lineWidth: 1)
                    }
                }
                .accessibilityLabel(accessibility)
        }

        private var accessibility: String {
            var parts = [day.day.formatted(.dateTime.month().day())]
            if day.swings > 0 { parts.append("\(day.swings) swings") }
            if day.rounds > 0 { parts.append("round played") }
            return parts.joined(separator: ", ")
        }
    }

    private struct Legend: View {
        let color: Color
        let text: String
        var ring = false

        var body: some View {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(ring ? Color.clear : color)
                    .overlay { if ring { RoundedRectangle(cornerRadius: 3).strokeBorder(color, lineWidth: 2) } }
                    .frame(width: 12, height: 12)
                Text(text)
            }
        }
    }
}

struct LatestRoundCard: View {
    let round: StoredRound

    private var score: String {
        guard let gross = round.grossScore else { return "–" }
        guard let toPar = round.toPar else { return "\(gross)" }
        return "\(gross) (\(toPar == 0 ? "E" : toPar > 0 ? "+\(toPar)" : "\(toPar)"))"
    }

    var body: some View {
        DashboardCard(
            title: "Latest round",
            subtitle: [round.courseName, round.date.formatted(.dateTime.month().day()),
                       round.holesPlayed.map { "\($0) holes" }, round.yardageLabel]
                .compactMap { $0 }.joined(separator: " · "),
            headline: score,
            kind: .round
        ) {
            HStack {
                miniStat("Putts", round.putts.map { "\($0)" })
                miniStat("Fairways", fairways)
                miniStat("Greens", round.greensInRegulation.map { "\($0)" })
                miniStat("Drive", Format.yards(round.driveAverageMeters.map(Units.yards(fromMeters:))))
            }
        }
    }

    private var fairways: String? {
        guard let hit = round.fairwaysHit else { return nil }
        let total = hit + (round.fairwaysLeft ?? 0) + (round.fairwaysRight ?? 0)
        return total > 0 ? "\(hit)/\(total)" : nil
    }

    private func miniStat(_ label: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value ?? "–").font(Theme.score(.title3)).foregroundStyle(Theme.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Home's masthead: the app icon and "D-Plane" at the top left, across from
/// Settings. Only Home has it; the other tabs keep plain titles. On iOS 26
/// the top bar would wrap it in a glass button, so that background is hidden.
private struct HomeMasthead: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.toolbar {
                ToolbarItem(placement: .topBarLeading) { Wordmark() }
                    .sharedBackgroundVisibility(.hidden)
            }
        } else {
            content.toolbar {
                ToolbarItem(placement: .topBarLeading) { Wordmark() }
            }
        }
    }

    private struct Wordmark: View {
        var body: some View {
            HStack(spacing: 8) {
                AppMark()
                    .frame(width: 26, height: 26)
                Text("D-Plane")
                    .font(Theme.display(.headline))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
            }
            .fixedSize()
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        }
    }
}
