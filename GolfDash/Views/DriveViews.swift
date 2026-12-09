import Charts
import SwiftData
import SwiftUI
import TrackManKit

struct DriveCard: View {
    let points: [DrivePoint]

    var body: some View {
        DashboardCard(
            title: "Average drive",
            subtitle: "Course rounds, \(Metrics.rollingWindow)-round average",
            headline: Format.yards(Metrics.headlineDrive(points))
        ) {
            if points.isEmpty {
                EmptyChartText("No course rounds with drive data yet.")
            } else {
                DriveChart(points: points)
                    .frame(height: 160)
            }
        }
    }
}

struct DriveChart: View {
    let points: [DrivePoint]

    var body: some View {
        Chart {
            ForEach(points) { point in
                PointMark(
                    x: .value("Date", point.date),
                    y: .value("Yards", point.yards)
                )
                .foregroundStyle(Theme.fairway.opacity(0.7))
                .symbolSize(24)
            }
            ForEach(points.filter { $0.rollingYards != nil }) { point in
                LineMark(
                    x: .value("Date", point.date),
                    y: .value("Rolling average", point.rollingYards ?? 0)
                )
                .foregroundStyle(Theme.pine)
                .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                .interpolationMethod(.monotone)
            }
            if let latest = points.last(where: { $0.rollingYards != nil }), let yards = latest.rollingYards {
                PointMark(
                    x: .value("Date", latest.date),
                    y: .value("Rolling average", yards)
                )
                .foregroundStyle(Theme.flag)
                .symbolSize(90)
            }
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .chartYAxisLabel("yards")
    }
}

struct DriveDetailView: View {
    let rounds: [StoredRound]
    /// Kept between visits, like the strokes time frame.
    @AppStorage("driveWindow") private var savedWindow = RoundWindow.all.rawValue

    private var window: Binding<RoundWindow> {
        Binding(get: { RoundWindow(rawValue: savedWindow) ?? .all }, set: { savedWindow = $0.rawValue })
    }

    /// Rolling values are computed over all rounds first, so the first rounds
    /// inside a short range still carry their average. Oldest first.
    private var points: [DrivePoint] {
        let all = Metrics.driveTrend(rounds.map(\.sample))
        return Array(window.wrappedValue.select(all, date: \.date).reversed())
    }

    private var roundsByID: [String: StoredRound] {
        Dictionary(rounds.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    var body: some View {
        List {
            Section {
                RoundWindowPicker(window: window)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            if !points.isEmpty {
                Section {
                    TileGrid {
                        StatTile(label: "Average drive", value: Format.yards(points.map(\.yards).reduce(0, +) / Double(points.count)) ?? "–",
                                 detail: "\(points.count) \(points.count == 1 ? "round" : "rounds")")
                        StatTile(label: "Best round", value: Format.yards(points.map(\.yards).max()) ?? "–",
                                 detail: "Highest round average")
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
            Section {
                if points.isEmpty {
                    EmptyChartText(window.wrappedValue == .all
                        ? "No rounds with drive data yet."
                        : "No rounds with drive data \(window.wrappedValue.phrase). Try a longer time frame.")
                } else {
                    DriveChart(points: points).frame(height: 240)
                    Text("Dots are each round's drive average. The line is the average of the last \(Metrics.rollingWindow) rounds, counting rounds before the time frame.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Section("Rounds") {
                ForEach(points.reversed()) { point in
                    let round = roundsByID[point.id]
                    NavigationLink {
                        if let round { RoundDetailView(round: round) }
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(round?.courseName ?? "Course round")
                                Text("\(point.date, format: .dateTime.month().day().year())\(round?.holesPlayed.map { " · \($0) holes" } ?? "")")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing) {
                                Text(Format.yards(point.yards) ?? "").monospacedDigit()
                                if let max = Format.yards(round?.driveMaxMeters.map(Units.yards(fromMeters:))) {
                                    Text("max \(max)").font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Average drive")
    }
}

struct EmptyChartText: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 80)
    }
}
