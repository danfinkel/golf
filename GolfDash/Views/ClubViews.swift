import Charts
import SwiftData
import SwiftUI
import TrackManKit

/// Every club from practice, driver included: how far each carries, how
/// wide its spread is, and where clubs overlap or leave a hole in the bag.
/// Tap a club for its own page.
struct ClubsView: View {
    @Query(sort: \StoredShot.date) private var allShots: [StoredShot]
    /// The app-wide time frame.
    @AppStorage(RoundWindow.storageKey) private var window: RoundWindow = .all

    private var report: BagReport {
        BagMetrics.report(allShots.filter { window.contains($0.date) }.map(\.record))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                TimeFramePicker(window: $window, includesLast5: false)

                let report = report
                if report.clubs.isEmpty {
                    DashboardCard(title: "No clubs yet",
                                  subtitle: "Hit at least \(BagMetrics.minimumShots) shots with a club in a TrackMan session and it shows up here.",
                                  headline: nil, showsChevron: false) { EmptyView() }
                } else {
                    BagTiles(report: report)
                    CarryLadderCard(report: report)
                    GapsCard(report: report)
                    ForEach(report.clubs) { club in
                        NavigationLink {
                            ClubDetailView(club: club.club)
                        } label: {
                            BagClubRow(club: club)
                        }
                        .buttonStyle(.plain)
                    }
                    Text("Median carry with the middle half of shots. Clubs with fewer than \(BagMetrics.minimumShots) shots are left out.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding()
        }
        .background(Theme.ground.ignoresSafeArea())
        .refreshesFromTrackMan()
        .navigationTitle("Clubs")
    }
}

/// One club from practice: carry, speeds, launch, its carry over time and
/// where its shots land. The driver's page also links to range vs course.
struct ClubDetailView: View {
    let club: String
    @Query private var clubShots: [StoredShot]
    /// The app-wide time frame.
    @AppStorage(RoundWindow.storageKey) private var window: RoundWindow = .all

    init(club: String) {
        self.club = club
        let name = club
        _clubShots = Query(filter: #Predicate<StoredShot> { $0.club == name }, sort: \StoredShot.date)
    }

    private var shots: [ShotSample] {
        clubShots.filter { window.contains($0.date) }.map(\.sample)
    }

    var body: some View {
        let shots = self.shots
        let summary = DriverMetrics.summary(shots, club: club)
        ScrollView {
            VStack(spacing: 14) {
                TimeFramePicker(window: $window, includesLast5: false)
                if summary.shots == 0 {
                    DashboardCard(title: "No \(ClubMetrics.label(club)) shots",
                                  subtitle: "None in this time frame. Try a longer one, or pull down to refresh.",
                                  headline: nil, showsChevron: false) {
                        EmptyView()
                    }
                } else {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        StatTile(label: "Carry", value: Format.yards(summary.carryYards) ?? "–",
                                 detail: Format.yards(summary.totalYards).map { "\($0) total" })
                        StatTile(label: "Ball speed", value: Format.mph(summary.ballSpeedMph) ?? "–",
                                 detail: summary.smashFactor.map { "Smash \($0.formatted(.number.precision(.fractionLength(2))))" })
                        StatTile(label: "Club speed", value: Format.mph(summary.clubSpeedMph) ?? "–",
                                 detail: summary.attackAngle.map { "Attack \(Format.degrees($0))" })
                        StatTile(label: "Launch", value: summary.launchAngle.map(Format.degrees) ?? "–",
                                 detail: summary.spinRate.map { "\(Int($0.rounded()).formatted()) rpm spin" })
                    }
                    PracticeTrendCard(days: DriverMetrics.days(shots, club: club))
                    DispersionCard(shots: shots.filter { $0.club.caseInsensitiveCompare(club) == .orderedSame }, summary: summary)
                    Text("\(summary.shots) \(ClubMetrics.label(club)) shots from practice sessions.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if DriverMetrics.isDriver(club) {
                    NavigationLink {
                        PracticeVsCourseView()
                    } label: {
                        DashboardCard(title: "Practice vs course", subtitle: "Range driver against tee shots in rounds",
                                      headline: nil) {
                            EmptyView()
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding()
        }
        .background(Theme.ground.ignoresSafeArea())
        .refreshesFromTrackMan()
        .navigationTitle(ClubMetrics.label(club))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct BagTiles: View {
    let report: BagReport

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            StatTile(label: "Clubs", value: "\(report.clubs.count)",
                     detail: "\(report.clubs.map(\.shots).reduce(0, +).formatted()) shots")
            StatTile(label: "Tightest gap", value: Format.yards(report.tightest?.yards) ?? "–",
                     detail: report.tightest.map { "\(ClubMetrics.label($0.longer)) to \(ClubMetrics.label($0.shorter))" })
            StatTile(label: "Widest gap", value: Format.yards(report.widest?.yards) ?? "–",
                     detail: report.widest.map { "\(ClubMetrics.label($0.longer)) to \(ClubMetrics.label($0.shorter))" })
            StatTile(label: "Least consistent", value: report.leastConsistent?.label ?? "–",
                     detail: report.leastConsistent.map { "±\(Int(($0.carrySpread / 2).rounded())) yd carry" })
        }
    }
}

/// Each club as a bar from its 25th to 75th percentile carry, with a dot at
/// the median. Overlapping bars are clubs doing the same job.
private struct CarryLadderCard: View {
    let report: BagReport

    var body: some View {
        DashboardCard(title: "Carry by club", subtitle: "Middle half of shots, dot at the median", headline: nil, showsChevron: false) {
            Chart(report.clubs) { club in
                BarMark(xStart: .value("Low", club.lowCarry), xEnd: .value("High", club.highCarry),
                        y: .value("Club", club.label), height: .ratio(0.55))
                    .foregroundStyle(Theme.fairway.opacity(0.55))
                    .cornerRadius(6)
                PointMark(x: .value("Median", club.medianCarry), y: .value("Club", club.label))
                    .foregroundStyle(Theme.pine)
                    .symbolSize(50)
                    .annotation(position: .trailing, spacing: 4) {
                        Text("\(Int(club.medianCarry.rounded()))")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
            }
            .chartXAxisLabel("carry, yards")
            .chartXScale(domain: .automatic(includesZero: false))
            .frame(height: CGFloat(max(report.clubs.count, 2)) * 34 + 30)
        }
    }
}

private struct GapsCard: View {
    let report: BagReport

    var body: some View {
        DashboardCard(title: "Gaps", subtitle: "Aim for \(Int(BagMetrics.tightGap))–\(Int(BagMetrics.wideGap)) yards between clubs", headline: nil, showsChevron: false) {
            if report.gaps.isEmpty {
                EmptyChartText("Two or more clubs with enough shots show gaps.")
            } else {
                VStack(spacing: 8) {
                    ForEach(report.gaps) { gap in
                        HStack {
                            Text("\(ClubMetrics.label(gap.longer)) → \(ClubMetrics.label(gap.shorter))")
                                .font(.subheadline)
                                .foregroundStyle(Theme.ink)
                            Spacer()
                            Text(Format.yards(gap.yards) ?? "")
                                .font(Theme.score(.body))
                                .foregroundStyle(Theme.ink)
                            badge(gap.kind)
                        }
                    }
                }
            }
        }
    }

    private func style(_ kind: BagGap.Kind) -> (text: String, color: Color) {
        switch kind {
        case .overlap: return ("Overlap", Theme.flag)
        case .tight: return ("Tight", .orange)
        case .good: return ("Good", Theme.pine)
        case .wide: return ("Wide", .orange)
        }
    }

    private func badge(_ kind: BagGap.Kind) -> some View {
        let (text, color) = style(kind)
        return Text(text)
            .font(.caption2.weight(.bold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.12), in: Capsule())
            .frame(width: 70, alignment: .trailing)
    }
}

private struct BagClubRow: View {
    let club: BagClub

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(club.label).font(.headline).foregroundStyle(Theme.ink)
                Text(details).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Format.yards(club.medianCarry) ?? "–").font(Theme.score(.title3)).foregroundStyle(Theme.pine)
                Text("\(Int(club.lowCarry.rounded()))–\(Int(club.highCarry.rounded())) yd")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: Theme.ink.opacity(0.06), radius: 1, y: 1)
    }

    private var details: String {
        var parts = ["\(club.shots) shots"]
        if let total = club.medianTotal { parts.append("\(Int(total.rounded())) total") }
        if let speed = club.ballSpeed { parts.append("\(Int(speed.rounded())) mph") }
        if let side = club.sideSpread { parts.append("±\(Int(side.rounded())) yd side") }
        return parts.joined(separator: " · ")
    }
}

/// Tee-shot results from rounds as one stacked bar: left, fairway, right.
struct FairwayCard: View {
    let split: FairwaySplit
    var subtitle = "All course rounds"

    var body: some View {
        DashboardCard(title: "Where tee shots finish", subtitle: subtitle, headline: nil, showsChevron: false) {
            GeometryReader { geo in
                let total = max(Double(split.total), 1)
                HStack(spacing: 2) {
                    segment(Theme.flag, Double(split.left) / total, geo.size.width)
                    segment(Theme.pine, Double(split.hit) / total, geo.size.width)
                    segment(Theme.flag, Double(split.right) / total, geo.size.width)
                }
            }
            .frame(height: 14)
            .clipShape(Capsule())
            HStack {
                label("Left", split.left)
                Spacer()
                label("Fairway", split.hit)
                Spacer()
                label("Right", split.right)
            }
        }
    }

    private func segment(_ color: Color, _ share: Double, _ width: CGFloat) -> some View {
        color.frame(width: max(0, width * share - 2))
    }

    private func label(_ text: String, _ count: Int) -> some View {
        VStack(spacing: 0) {
            Text("\(Format.percent(Double(count) / Double(max(split.total, 1))) ?? "")")
                .font(Theme.score(.title3)).foregroundStyle(Theme.ink)
            Text(text).font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Average carry per practice day, with ball speed in the detail.
struct PracticeTrendCard: View {
    let days: [DriverDay]

    var body: some View {
        DashboardCard(title: "Practice carry", subtitle: "Average per session day", headline: Format.yards(days.last?.carryYards), showsChevron: false) {
            if days.count < 2 {
                EmptyChartText("Two or more practice days with this club draw a trend.")
            } else {
                Chart(days) { day in
                    if let carry = day.carryYards {
                        LineMark(x: .value("Day", day.day, unit: .day), y: .value("Carry", carry))
                            .foregroundStyle(Theme.pine)
                            .interpolationMethod(.monotone)
                        PointMark(x: .value("Day", day.day, unit: .day), y: .value("Carry", carry))
                            .foregroundStyle(day.id == days.last?.id ? Theme.flag : Theme.fairway)
                            .symbolSize(day.id == days.last?.id ? 80 : 30)
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartYAxisLabel("yards")
                .frame(height: 160)
            }
        }
    }
}

/// Where practice drives land: carry against left/right, target line at 0.
struct DispersionCard: View {
    let shots: [ShotSample]
    let summary: DriverSummary

    private struct Dot: Identifiable {
        let id: Int
        let side: Double
        let carry: Double
    }

    private var dots: [Dot] {
        shots.enumerated().compactMap { index, shot in
            guard let side = shot.carrySide, let carry = shot.carry else { return nil }
            return Dot(id: index, side: Units.yards(fromMeters: side), carry: Units.yards(fromMeters: carry))
        }
    }

    var body: some View {
        DashboardCard(
            title: "Dispersion",
            subtitle: summary.sideSpreadYards.map { "Spread ±\(Int($0.rounded())) yd left to right" } ?? "Left and right of target",
            headline: nil,
            showsChevron: false
        ) {
            let limit = max(30, (dots.map { abs($0.side) }.max() ?? 30).rounded(.up))
            Chart {
                RuleMark(x: .value("Target", 0))
                    .foregroundStyle(Theme.ink.opacity(0.25))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                ForEach(dots) { dot in
                    PointMark(x: .value("Side", dot.side), y: .value("Carry", dot.carry))
                        .foregroundStyle(abs(dot.side) > DriverMetrics.missYards ? Theme.flag : Theme.pine)
                        .opacity(0.75)
                        .symbolSize(28)
                }
            }
            .chartXScale(domain: -limit...limit)
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXAxisLabel("yards left · right")
            .chartYAxisLabel("carry")
            .frame(height: 220)
            HStack {
                Text("Miss left \(Format.percent(summary.missLeftShare) ?? "–")")
                Spacer()
                Text("Miss right \(Format.percent(summary.missRightShare) ?? "–")")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            Text("A miss is more than \(Int(DriverMetrics.missYards)) yards off line.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }
}
