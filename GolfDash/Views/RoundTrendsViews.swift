import Charts
import SwiftData
import SwiftUI
import TrackManKit

/// Cross-round trends for a chosen time frame: what happened to the
/// handicap and why, fairways, greens and putts over time, and where
/// strokes are lost.
struct RoundTrendsView: View {
    @Query(sort: \StoredRound.date) private var allRounds: [StoredRound]
    @Query(sort: \StoredHandicap.date) private var history: [StoredHandicap]
    /// The app-wide time frame.
    @AppStorage(RoundWindow.storageKey) private var range: RoundWindow = .all
    @AppStorage(StrokesBaselineLevel.storageKey) private var baseline: StrokesBaselineLevel = .tour
    @State private var metric: TrendMetric = .score

    private var rounds: [StoredRound] {
        // Oldest first, as the trends expect.
        Array(range.select(allRounds.filter(\.isFinished), date: \.date).reversed())
    }

    /// Where the time frame starts: its date, or the first of the last 5 rounds.
    private var start: Date? {
        range == .last5 ? rounds.first?.date : range.start()
    }

    private func makeReport() -> TrendsReport {
        let start = self.start
        let window = history.filter { entry in start.map { entry.date >= $0 } ?? true }
        let before = start.flatMap { start in history.last { $0.date < start }?.value }
        let inputs = rounds.map { round in
            RoundInput(id: round.id, date: round.date, holesPlayed: round.holesPlayed, toPar: round.toPar,
                       fairwaysHit: round.fairwaysHit,
                       fairwaysMissed: round.fairwaysHit == nil ? nil : (round.fairwaysLeft ?? 0) + (round.fairwaysRight ?? 0),
                       greensInRegulation: round.greensInRegulation, putts: round.putts, holes: round.holes)
        }
        return RoundTrends.analyze(rounds: inputs, handicap: window.map { (date: $0.date, value: $0.value) }, before: before, baseline: baseline)
    }

    var body: some View {
        let report = makeReport()
        ScrollView {
            VStack(spacing: 14) {
                TimeFramePicker(window: $range)

                if report.rounds == 0 {
                    DashboardCard(title: "No rounds", subtitle: "Nothing finished in this time frame", headline: nil, showsChevron: false) {
                        EmptyChartText("Try a longer time frame.")
                    }
                } else {
                    HandicapStoryCard(story: report.story, rounds: report.rounds)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        ForEach(TrendMetric.allCases) { metric in
                            if let trend = report.trend(metric) {
                                TrendTile(trend: trend)
                            }
                        }
                    }
                    TrendChartCard(report: report, metric: $metric)
                    NavigationLink {
                        StrokesDetailView()
                    } label: {
                        StrokesGainedCard(report: report.strokes, showsChevron: true, window: range)
                    }
                    .buttonStyle(.plain)
                    Text("Early and recent compare the first half of the rounds in this time frame with the second half. Rounds of 9 holes are scaled to 18. \(report.rounds) rounds.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding()
        }
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle("Trends")
        .navigationBarTitleDisplayMode(.inline)
    }
}

enum TrendFormat {
    static func value(_ metric: TrendMetric, _ value: Double?) -> String {
        guard let value else { return "–" }
        switch metric {
        case .score: return signed(value)
        case .fairways, .greens: return Format.percent(value) ?? "–"
        case .putts: return value.formatted(.number.precision(.fractionLength(1)))
        }
    }

    static func change(_ trend: MetricTrend) -> String? {
        guard let change = trend.change else { return nil }
        let size: String
        switch trend.metric {
        case .fairways, .greens: size = "\(Int((abs(change) * 100).rounded())) pts"
        case .score, .putts: size = abs(change).formatted(.number.precision(.fractionLength(1)))
        }
        switch trend.direction {
        case .steady: return "Steady vs early rounds"
        case .unknown: return nil
        case .better, .worse:
            return "\(change > 0 ? "Up" : "Down") \(size), \(trend.direction == .better ? "better" : "worse")"
        }
    }

    static func signed(_ value: Double) -> String {
        let text = abs(value).formatted(.number.precision(.fractionLength(1)))
        return value >= 0 ? "+\(text)" : "−\(text)"
    }
}

/// The handicap read: what moved, and what's behind it.
struct HandicapStoryCard: View {
    let story: HandicapStory
    let rounds: Int

    private var headlineValue: String? {
        guard let change = story.handicapChange else { return nil }
        if abs(change) < 0.05 { return "±0" }
        return TrendFormat.signed(change)
    }

    var body: some View {
        DashboardCard(title: story.headline, subtitle: subtitle, headline: headlineValue, showsChevron: false) {
            Text(story.body)
                .font(.subheadline)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if !story.components.isEmpty {
                Chart(story.components) { shift in
                    BarMark(x: .value("Change", shift.gain), y: .value("Part", shift.label), height: .ratio(0.6))
                        .foregroundStyle(shift.gain >= 0 ? Theme.fairway : Theme.flag)
                        .cornerRadius(4)
                        .annotation(position: shift.gain < 0 ? .leading : .trailing, spacing: 4) {
                            Text(TrendFormat.signed(shift.gain)).font(.caption.weight(.semibold)).foregroundStyle(Theme.ink)
                        }
                }
                .chartXScale(domain: .automatic(includesZero: true))
                .frame(height: CGFloat(story.components.count) * 32 + 24)
                Text("Strokes gained per 18, recent rounds minus early rounds. Right of zero is better.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if rounds >= 4 {
                Text("Splitting by part of the game needs \(RoundTrends.minimumHolesPerHalf) holes followed tee to cup in both the early and recent rounds; this time frame has \(story.trackedHoles.early) and \(story.trackedHoles.late). So this reads fairways, greens and putts instead.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var subtitle: String {
        if let start = story.startHandicap, let end = story.endHandicap {
            return "Handicap \(Format.handicap(start)) to \(Format.handicap(end))"
        }
        return "No handicap history in this time frame"
    }
}

struct TrendTile: View {
    let trend: MetricTrend

    var body: some View {
        StatTile(label: trend.metric == .score ? "Score per 18" : trend.metric.title,
                 value: TrendFormat.value(trend.metric, trend.average),
                 detail: TrendFormat.change(trend) ?? trend.metric.detail)
    }
}

/// One metric round by round, with a five-round average through it.
struct TrendChartCard: View {
    let report: TrendsReport
    @Binding var metric: TrendMetric

    var body: some View {
        let trend = report.trend(metric)
        let points = trend?.points ?? []
        DashboardCard(title: "Round by round", subtitle: metric.detail, headline: nil, showsChevron: false) {
            Picker("Stat", selection: $metric) {
                ForEach(TrendMetric.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            if points.count < 2 {
                EmptyChartText("Two or more rounds with this stat draw a trend.")
            } else {
                Chart {
                    ForEach(points) { point in
                        PointMark(x: .value("Date", point.date), y: .value(metric.title, plotted(point.value)))
                            .foregroundStyle(Theme.fairway.opacity(0.8))
                            .symbolSize(30)
                    }
                    ForEach(points) { point in
                        LineMark(x: .value("Date", point.date), y: .value("Average", plotted(point.rolling)))
                            .foregroundStyle(Theme.pine)
                            .lineStyle(StrokeStyle(lineWidth: 2.5))
                            .interpolationMethod(.monotone)
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 200)
                Text(caption)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Shares plot as percentages.
    private func plotted(_ value: Double) -> Double { metric.isShare ? value * 100 : value }

    private var caption: String {
        let direction = metric.higherIsBetter ? "Higher is better." : "Lower is better."
        return "Dots are rounds; the line is the average of the last five. \(direction)"
    }
}
