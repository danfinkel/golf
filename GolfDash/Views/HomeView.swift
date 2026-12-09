import SwiftData
import SwiftUI
import TrackManKit

/// The landing tab: headline numbers for the month shown on the calendar,
/// the calendar, the latest round and recent swing volume.
struct HomeView: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.modelContext) private var context
    @ObservedObject var sync: SyncService
    @Query(sort: \StoredRound.date) private var allRounds: [StoredRound]
    private var rounds: [StoredRound] { allRounds.filter(\.isFinished) }
    @Query(sort: \StoredActivity.date) private var activities: [StoredActivity]
    @Query(filter: #Predicate<StoredShot> { $0.club == "Driver" }) private var drives: [StoredShot]
    @State private var showSettings = false
    @State private var month = Date()
    @State private var showDeepDive = false

    @Query(sort: \StoredHandicap.date) private var handicapHistory: [StoredHandicap]

    private var samples: [ActivitySample] { activities.map(\.sample) }
    /// The month picked on the calendar; the tiles above it follow it.
    private var shownMonth: DateInterval? { HomeMetrics.month(containing: month) }
    private var isCurrentMonth: Bool { Calendar.current.isDate(month, equalTo: Date(), toGranularity: .month) }
    /// "this month", or "in Oct" for an earlier month.
    private var monthPhrase: String {
        isCurrentMonth ? "this month" : "in \(month.formatted(.dateTime.month(.abbreviated)))"
    }

    private var monthSwings: Int {
        HomeMetrics.totalSwings(samples, from: shownMonth?.start, to: shownMonth?.end)
    }

    private var practiceDaysInMonth: Int {
        HomeMetrics.monthLog(containing: month, activities: samples, roundDates: []).filter { $0.sessions > 0 }.count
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
            StatTile(label: "Handicap", value: Format.handicap(hcp), detail: "TrackMan handicap", linked: true)
        } else if let round = handicapRound, let course = round.courseHandicap {
            StatTile(label: "Handicap", value: Format.handicap(course),
                     detail: "Course hcp, \(round.date.formatted(.dateTime.month().day()))", linked: true)
        } else {
            StatTile(label: "Handicap", value: "–", detail: "Not set in TrackMan", linked: true)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    SyncStatusView(sync: sync)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        NavigationLink {
                            PracticeDetailView()
                        } label: {
                            StatTile(label: "Swings \(monthPhrase)", value: monthSwings.formatted(),
                                     detail: "\(practiceDaysInMonth) practice \(practiceDaysInMonth == 1 ? "day" : "days")", linked: true)
                        }
                        NavigationLink {
                            HandicapDetailView(sync: sync)
                        } label: {
                            handicapTile
                        }
                        NavigationLink {
                            PracticeDetailView()
                        } label: {
                            StatTile(label: isCurrentMonth ? "Streak" : "Longest streak", value: "\(streak) \(streak == 1 ? "day" : "days")",
                                     detail: isCurrentMonth ? "Days in a row on TrackMan" : "Days in a row \(monthPhrase)", linked: true)
                        }
                        NavigationLink {
                            RoundsListView()
                        } label: {
                            StatTile(label: "Rounds \(monthPhrase)", value: "\(roundsInMonth)",
                                     detail: "\(rounds.count) all time", linked: true)
                        }
                    }
                    .buttonStyle(.plain)
                    MonthCalendarCard(month: $month, activities: samples, roundDates: rounds.map(\.date))
                    if let latest = rounds.last {
                        NavigationLink {
                            RoundDetailView(round: latest)
                        } label: {
                            LatestRoundCard(round: latest)
                        }
                        .buttonStyle(.plain)
                    }
                    NavigationLink {
                        PracticeVsCourseView()
                    } label: {
                        PracticeVsCourseCard(comparison: PracticeVsCourse.drive(practice: drives.map(\.record), course: rounds.flatMap(\.holes)))
                    }
                    .buttonStyle(.plain)
                    Button {
                        showDeepDive = true
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "sparkle.magnifyingglass")
                                .font(.title2)
                                .foregroundStyle(Theme.flag)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Analyze sessions").font(.headline).foregroundStyle(.white)
                                Text("Path, speed, strike or ball flight").font(.subheadline).foregroundStyle(.white.opacity(0.8))
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.white.opacity(0.7))
                        }
                        .padding()
                        .background(
                            Theme.roundHeader,
                            in: RoundedRectangle(cornerRadius: 16)
                        )
                    }
                    .buttonStyle(.plain)
                    NavigationLink {
                        RoutinesView()
                    } label: {
                        RoutinesHomeCard()
                    }
                    .buttonStyle(.plain)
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
            .navigationTitle(session.displayName.map { "Hi, \($0)" } ?? "Home")
            .refreshable { await sync.sync(session: session, context: context) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView(sync: sync)
                    .themed()
            }
            .fullScreenCover(isPresented: $showDeepDive) {
                DeepDiveFlow()
                    .themed()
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
                    Text("\(active) TrackMan \(active == 1 ? "day" : "days")").font(.subheadline).foregroundStyle(.secondary)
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
            subtitle: [round.courseName, round.date.formatted(.dateTime.month().day()), round.holesPlayed.map { "\($0) holes" }]
                .compactMap { $0 }.joined(separator: " · "),
            headline: score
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
