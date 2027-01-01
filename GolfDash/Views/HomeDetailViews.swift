import Charts
import SwiftData
import SwiftUI
import TrackManKit

/// Swings in practice and rounds, and practice volume: this month, all time, per month,
/// per day and streaks.
struct PracticeDetailView: View {
    @Query(filter: #Predicate<StoredActivity> { $0.roundID == nil }, sort: \StoredActivity.date) private var activities: [StoredActivity]
    @Query(sort: \StoredRound.date) private var allRounds: [StoredRound]

    private var samples: [ActivitySample] { activities.map(\.sample) }
    private var roundSamples: [ActivitySample] { allRounds.compactMap(\.swingSample) }
    private var thisMonth: DateInterval? { HomeMetrics.month(containing: Date()) }
    private var monthly: [MonthSwings] { HomeMetrics.monthlySwings(samples, rounds: roundSamples, endingAt: Date()) }
    private var daily: [DailySwings] { Metrics.dailySwings(samples + roundSamples, endingAt: Date()) }
    private var sessions: Int { activities.filter { ($0.strokeCount ?? 0) > 0 }.count }

    private var activeDays: Set<Date> {
        let calendar = Calendar.current
        return Set(samples.filter { ($0.strokeCount ?? 0) > 0 }.map { calendar.startOfDay(for: $0.date) })
            .union(allRounds.filter(\.isFinished).map { calendar.startOfDay(for: $0.date) })
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    StatTile(label: "This month", value: HomeMetrics.totalSwings(samples + roundSamples, from: thisMonth?.start, to: thisMonth?.end).formatted(),
                             detail: "\(monthly.last?.practiceDays ?? 0) practice days")
                    StatTile(label: "All time", value: HomeMetrics.totalSwings(samples + roundSamples).formatted(),
                             detail: "\(sessions) sessions, \(roundSamples.count) rounds")
                    StatTile(label: "Current streak", value: days(HomeMetrics.streak(activeDays: activeDays, today: Date())),
                             detail: "Practice or rounds")
                    StatTile(label: "Longest streak", value: days(HomeMetrics.longestStreak(activeDays: activeDays)), detail: "All time")
                }
                DashboardCard(title: "Swings per month", subtitle: "Practice and rounds, putting excluded",
                              headline: nil, showsChevron: false) {
                    Chart(monthly) { month in
                        BarMark(x: .value("Month", month.month, unit: .month), y: .value("Swings", month.swings))
                            .foregroundStyle(month.id == monthly.last?.id ? Theme.pine : Theme.fairway)
                    }
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .month, count: 2)) { _ in
                            AxisValueLabel(format: .dateTime.month(.abbreviated))
                        }
                    }
                    .frame(height: 170)
                    if let best = monthly.max(by: { $0.swings < $1.swings }), best.swings > 0 {
                        Text("Busiest month: \(best.month.formatted(.dateTime.month(.wide).year())), \(best.swings.formatted()) swings")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                NavigationLink {
                    SwingsDetailView(days: daily)
                } label: {
                    SwingsCard(days: daily)
                }
                .buttonStyle(.plain)
                DashboardCard(title: "Practice days per month", subtitle: "Days with at least one session",
                              headline: nil, showsChevron: false) {
                    Chart(monthly) { month in
                        BarMark(x: .value("Month", month.month, unit: .month), y: .value("Days", month.practiceDays))
                            .foregroundStyle(Theme.flag)
                    }
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .month, count: 2)) { _ in
                            AxisValueLabel(format: .dateTime.month(.abbreviated))
                        }
                    }
                    .frame(height: 140)
                }
            }
            .padding()
        }
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle("Practice")
    }

    private func days(_ n: Int) -> String { "\(n) \(n == 1 ? "day" : "days")" }
}

/// Handicap over time from TrackMan's history, plus the course handicap
/// assigned each round.
struct HandicapDetailView: View {
    @EnvironmentObject private var session: AppSession
    @ObservedObject var sync: SyncService
    @Query(sort: \StoredHandicap.date) private var history: [StoredHandicap]
    @Query(sort: \StoredRound.date) private var allRounds: [StoredRound]
    /// The app-wide time frame.
    @AppStorage(RoundWindow.storageKey) private var range: RoundWindow = .all

    private var shown: [StoredHandicap] {
        history.filter { range.contains($0.date) }
    }

    /// Rounds the current handicap is averaged from; a dash until a sync says.
    private var roundsCounted: String {
        let known = shown.compactMap(\.isInAverage)
        return known.isEmpty && !shown.isEmpty ? "–" : "\(known.filter { $0 }.count)"
    }

    private var rounds: [StoredRound] { allRounds.filter { $0.isFinished && $0.courseHandicap != nil } }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    StatTile(label: session.usesFiles || session.isDemo ? "Handicap" : "TrackMan handicap", value: (sync.handicap ?? history.last?.value).map(Format.handicap) ?? "–",
                             detail: "Current")
                    StatTile(label: "Change", value: change ?? "–", detail: changeDetail)
                    StatTile(label: "Lowest", value: shown.map(\.value).min().map(Format.handicap) ?? "–", detail: "In this time frame")
                    StatTile(label: "Rounds counted", value: roundsCounted, detail: "Of \(shown.count) handicap updates")
                }
                DashboardCard(title: "Handicap over time", subtitle: "After each handicap update", headline: nil, showsChevron: false) {
                    TimeFramePicker(window: $range, includesLast5: false)
                    if shown.count < 2 {
                        EmptyChartText(history.isEmpty
                            ? (session.usesFiles ? "No handicap history yet. Import a CSV with dates and handicaps." : "No handicap history downloaded yet. Pull down to refresh.")
                            : "Not enough handicap history in this time frame. Try All.")
                        if history.isEmpty, let issue = sync.handicapIssue {
                            Text("TrackMan said: \(issue)").font(.caption).foregroundStyle(.secondary)
                        }
                    } else {
                        Chart(shown) { entry in
                            LineMark(x: .value("Date", entry.date), y: .value("Handicap", entry.value))
                                .foregroundStyle(Theme.pine)
                                .interpolationMethod(.stepEnd)
                            PointMark(x: .value("Date", entry.date), y: .value("Handicap", entry.value))
                                .foregroundStyle(entry.id == shown.last?.id ? Theme.flag : Theme.pine)
                                .symbolSize(entry.id == shown.last?.id ? 80 : 24)
                        }
                        .chartYScale(domain: .automatic(includesZero: false))
                        .frame(height: 200)
                        Text("Lower is better. Each step is a round that updated your handicap.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if !shown.isEmpty {
                    DashboardCard(title: "Recent updates", subtitle: "Score differential is how a round rated against the course", headline: nil, showsChevron: false) {
                        ForEach(shown.suffix(8).reversed()) { entry in
                            HStack {
                                Text(entry.date, format: .dateTime.month().day().year())
                                Spacer()
                                if let diff = entry.scoreDifferential {
                                    Text("Diff \(diff.formatted(.number.precision(.fractionLength(1))))")
                                        .foregroundStyle(.secondary)
                                }
                                Text(Format.handicap(entry.value)).font(Theme.score(.title3)).foregroundStyle(Theme.pine)
                                    .frame(width: 56, alignment: .trailing)
                            }
                            .font(.subheadline)
                        }
                    }
                }
                DashboardCard(title: "Course handicap by round", subtitle: "Strokes you were given each round",
                              headline: nil, showsChevron: false) {
                    if rounds.isEmpty {
                        EmptyChartText("No rounds with a course handicap yet.")
                    } else {
                        Chart(rounds) { round in
                            PointMark(x: .value("Date", round.date), y: .value("Course handicap", round.courseHandicap ?? 0))
                                .foregroundStyle(Theme.fairway)
                        }
                        .chartYScale(domain: .automatic(includesZero: false))
                        .frame(height: 140)
                        Text("Course handicap depends on the course and tees, so it moves even when your handicap does not.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .padding()
        }
        .background(Theme.ground.ignoresSafeArea())
        .refreshesFromTrackMan()
        .navigationTitle("Handicap")
    }

    private var changeDetail: String? {
        guard let start = range.start() ?? shown.first?.date else { return nil }
        return "Since \(start.formatted(.dateTime.month().day().year()))"
    }

    private var change: String? {
        // Baseline: the handicap just before the range starts, or the first
        // value in it. Not `previous` on the first record: for a new player
        // TrackMan sets that to its 54.0 starting placeholder.
        let before = range.start().flatMap { start in history.last { $0.date < start }?.value }
        guard let first = before ?? shown.first?.value, let last = shown.last?.value, !shown.isEmpty else { return nil }
        let delta = last - first
        if abs(delta) < 0.05 { return "No change" }
        return (delta > 0 ? "+" : "−") + abs(delta).formatted(.number.precision(.fractionLength(1)))
    }
}
