import Charts
import SwiftData
import SwiftUI
import TrackManKit

/// Club gapping from practice: how far each club carries, how wide its
/// spread is, and where clubs overlap or leave a hole in the bag.
struct BagView: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.modelContext) private var context
    @ObservedObject var sync: SyncService
    @Query(sort: \StoredShot.date) private var allShots: [StoredShot]
    @State private var range: DriverView.PracticeRange = .ninety

    private var report: BagReport {
        let shots = range.start.map { start in allShots.filter { $0.date >= start } } ?? allShots
        return BagMetrics.report(shots.map(\.record))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    SyncStatusView(sync: sync)
                    Picker("Range", selection: $range) {
                        ForEach(DriverView.PracticeRange.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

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
                            BagClubRow(club: club)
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
            .navigationTitle("Bag")
            .refreshable { await sync.sync(session: session, context: context) }
        }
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
        HStack(alignment: .firstTextBaseline) {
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
