import Charts
import SwiftData
import SwiftUI
import TrackManKit

/// The Home card: how the practice driver carries over to the course.
struct PracticeVsCourseCard: View {
    let comparison: DriveComparison

    var body: some View {
        DashboardCard(title: "Practice vs course", subtitle: "Driver on the range against tee shots in rounds",
                      headline: comparison.carryChange.map { "\($0 >= 0 ? "+" : "")\(Int($0.rounded())) yd" }) {
            HStack(spacing: 0) {
                column("Practice carry", comparison.practice?.carry)
                column("Course carry", comparison.course?.carry)
                column("Course spread", comparison.course?.sideSpread)
            }
        }
    }

    private func column(_ label: String, _ yards: Double?) -> some View {
        VStack(spacing: 2) {
            Text(yards.map { "\(Int($0.rounded()))" } ?? "–").font(Theme.score(.title3)).foregroundStyle(Theme.ink)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct PracticeVsCourseView: View {
    @Query(filter: #Predicate<StoredShot> { $0.club == "Driver" }, sort: \StoredShot.date) private var drives: [StoredShot]
    @Query(sort: \StoredRound.date) private var allRounds: [StoredRound]
    @Query(filter: #Predicate<StoredActivity> { $0.roundID == nil }, sort: \StoredActivity.date) private var activities: [StoredActivity]
    @Query(sort: \StoredHandicap.date) private var handicaps: [StoredHandicap]
    @State private var months = 12

    private var rounds: [StoredRound] { allRounds.filter(\.isFinished) }

    var body: some View {
        let comparison = PracticeVsCourse.drive(practice: drives.map(\.record), course: rounds.flatMap(\.holes))
        let link = PracticeVsCourse.link(
            swings: HomeMetrics.monthlySwings(activities.map(\.sample), endingAt: Date(), months: months),
            rounds: rounds.compactMap { round in
                guard let holes = round.holesPlayed, let toPar = round.toPar else { return nil }
                return ScoredRound(date: round.date, holes: holes, toPar: toPar)
            },
            handicaps: handicaps.map { (date: $0.date, value: $0.value) }
        )
        ScrollView {
            VStack(spacing: 14) {
                SectionTitle("Driver")
                DriveComparisonCard(comparison: comparison)

                SectionTitle("Practice and scoring")
                // Month by month needs at least half a year, so this one
                // picker counts months rather than using the app's time frame.
                Picker("Months", selection: $months) {
                    Text("6M").tag(6)
                    Text("1Y").tag(12)
                    Text("2Y").tag(24)
                }
                .pickerStyle(.segmented)
                MonthlyLinkCard(link: link)
                CorrelationCard(link: link)
            }
            .padding()
        }
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle("Practice vs course")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct DriveComparisonCard: View {
    let comparison: DriveComparison

    private struct Row: Identifiable {
        let id: String
        let practice: String
        let course: String
        let change: String?
    }

    private var rows: [Row] {
        let p = comparison.practice, c = comparison.course
        func yd(_ v: Double?) -> String { v.map { "\(Int($0.rounded())) yd" } ?? "–" }
        func delta(_ v: Double?, unit: String) -> String? {
            v.map { "\($0 >= 0 ? "+" : "−")\(Int(abs($0).rounded())) \(unit)" }
        }
        return [
            Row(id: "Carry", practice: yd(p?.carry), course: yd(c?.carry), change: delta(comparison.carryChange, unit: "yd")),
            Row(id: "Total", practice: yd(p?.total), course: yd(c?.total), change: nil),
            Row(id: "Ball speed", practice: Format.mph(p?.ballSpeed) ?? "–", course: Format.mph(c?.ballSpeed) ?? "–",
                change: delta(comparison.ballSpeedChange, unit: "mph")),
            Row(id: "Side spread", practice: p?.sideSpread.map { "±\(Int($0.rounded())) yd" } ?? "–",
                course: c?.sideSpread.map { "±\(Int($0.rounded())) yd" } ?? "–", change: delta(comparison.spreadChange, unit: "yd")),
            Row(id: "Off line", practice: Format.percent(p?.missShare) ?? "–", course: Format.percent(c?.missShare) ?? "–", change: nil),
            Row(id: "Shots", practice: "\(p?.shots ?? 0)", course: "\(c?.shots ?? 0)", change: nil),
        ]
    }

    var body: some View {
        DashboardCard(title: "Range driver vs course driver", subtitle: "Medians; course is driver tee shots on par 4s and 5s", headline: nil, showsChevron: false) {
            if comparison.course == nil {
                EmptyChartText("Needs rounds with shot tracking where the driver was used off the tee.")
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    Text("")
                    Text("Practice").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text("Course").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text("Change").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                ForEach(rows) { row in
                    GridRow {
                        Text(row.id).font(.subheadline).foregroundStyle(Theme.ink)
                        Text(row.practice).font(Theme.score(.body))
                        Text(row.course).font(Theme.score(.body))
                        Text(row.change ?? "").font(Theme.score(.body)).foregroundStyle(Theme.pine)
                    }
                }
            }
            Text("Off line means more than \(Int(DriverMetrics.missYards)) yards left or right at carry. Range mats and perfect lies usually add a few yards and tighten the spread.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

private struct MonthlyLinkCard: View {
    let link: PracticeLink

    var body: some View {
        DashboardCard(title: "Swings and scores by month", subtitle: "Bars are swings; dots are strokes over par per 18", headline: nil, showsChevron: false) {
            Chart(link.months) { month in
                BarMark(x: .value("Month", month.month, unit: .month), y: .value("Swings", month.swings))
                    .foregroundStyle(Theme.fairway.opacity(0.7))
            }
            .chartYAxisLabel("swings")
            .frame(height: 120)
            Chart(link.months.filter { $0.toParPer18 != nil }) { month in
                LineMark(x: .value("Month", month.month, unit: .month), y: .value("Over par", month.toParPer18 ?? 0))
                    .foregroundStyle(Theme.pine)
                PointMark(x: .value("Month", month.month, unit: .month), y: .value("Over par", month.toParPer18 ?? 0))
                    .foregroundStyle(Theme.flag)
                    .annotation(position: .top, spacing: 2) {
                        Text("+\(Int((month.toParPer18 ?? 0).rounded()))").font(.caption2).foregroundStyle(.secondary)
                    }
            }
            .chartXScale(domain: (link.months.first?.month ?? Date())...(link.months.last?.month ?? Date()))
            .chartYScale(domain: .automatic(includesZero: false))
            .chartYAxisLabel("over par / 18")
            .frame(height: 120)
            if link.scoringMonths == 0 {
                EmptyChartText("No finished rounds in this range.")
            }
        }
    }
}

private struct CorrelationCard: View {
    let link: PracticeLink

    var body: some View {
        DashboardCard(title: "Does practice show up?", subtitle: "Month by month", headline: nil, showsChevron: false) {
            VStack(alignment: .leading, spacing: 10) {
                line(title: "Swings vs scoring", r: link.scoringCorrelation, months: link.scoringMonths,
                     good: "more practice went with lower scores", bad: "more practice went with higher scores")
                line(title: "Swings vs handicap change", r: link.handicapCorrelation, months: link.handicapMonths,
                     good: "busier months saw the handicap drop", bad: "busier months saw the handicap rise")
                if let split = link.busyVersusQuiet {
                    Text("In months over \(split.cutoff.formatted()) swings you averaged \(over(split.busy)) per 18, against \(over(split.quiet)) in quieter months.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.ink)
                }
                Text("Correlation is not cause: weather, courses and how you practice all move these numbers, and a few months is a small sample.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func over(_ value: Double) -> String {
        "+\(value.formatted(.number.precision(.fractionLength(1))))"
    }

    private func sentence(r: Double, months: Int, good: String, bad: String) -> String {
        if abs(r) < 0.2 { return "No real link over \(months) months." }
        let strength = PracticeVsCourse.strength(r)
        let capitalized = strength.prefix(1).uppercased() + String(strength.dropFirst())
        return "\(capitalized): \(r < 0 ? good : bad), over \(months) months."
    }

    @ViewBuilder
    private func line(title: String, r: Double?, months: Int, good: String, bad: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.headline).foregroundStyle(Theme.ink)
                Spacer()
                Text(r.map { "r = \($0.formatted(.number.precision(.fractionLength(2))))" } ?? "–")
                    .font(Theme.score(.body)).foregroundStyle(Theme.pine)
            }
            if let r {
                Text(sentence(r: r, months: months, good: good, bad: bad))
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text("Needs at least \(PracticeVsCourse.minimumMonths) months with data (\(months) so far).")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}
