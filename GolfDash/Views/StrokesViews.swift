import Charts
import SwiftData
import SwiftUI
import TrackManKit

private func signed(_ value: Double) -> String {
    let text = abs(value).formatted(.number.precision(.fractionLength(1)))
    return value >= 0 ? "+\(text)" : "−\(text)"
}

/// A handicap as golfers write it: a plus handicap gets a "+".
func handicapText(_ value: Double) -> String {
    let text = abs(value).formatted(.number.precision(.fractionLength(1)))
    return value < -0.05 ? "+\(text)" : text
}

/// "a 12.4" or "an 8.1", as said aloud.
func handicapWithArticle(_ value: Double) -> String {
    let text = handicapText(value)
    let an = text.hasPrefix("8") || text.hasPrefix("11.") || text.hasPrefix("18.")
    return (an ? "an " : "a ") + text
}

/// How strokes gained pages show each part of the game: strokes gained
/// against the baseline in Settings, or the handicap it plays to. One
/// choice for the whole app, so flipping it on one page holds on all.
enum StrokesDisplay: String, CaseIterable, Identifiable {
    case strokesGained, handicap

    static let storageKey = "strokesDisplay"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .strokesGained: return "Strokes gained"
        case .handicap: return "Handicap"
        }
    }
}

struct StrokesDisplayPicker: View {
    @Binding var display: StrokesDisplay

    var body: some View {
        Picker("Show as", selection: $display) {
            ForEach(StrokesDisplay.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
    }
}

/// Strokes gained by part of the game as bars either side of zero, or the
/// handicap each part plays to.
struct StrokesGainedCard: View {
    let report: StrokesReport
    /// One round shows its own totals; many rounds show a per-18 average.
    var perRound = false
    var showsChevron = false
    /// The time frame the rounds were picked from, when there's a choice.
    var window: RoundWindow?
    @AppStorage(StrokesDisplay.storageKey) private var display: StrokesDisplay = .strokesGained

    private struct Bar: Identifiable {
        let id: String
        let title: String
        let value: Double
    }

    /// Totals rather than a per-18 rate: for one round, and whenever fewer
    /// than 18 holes could be followed, where scaling up one bad hole would
    /// blow it out of proportion.
    private var showsTotals: Bool { perRound || report.holes < 18 }

    private var showsHandicap: Bool { display == .handicap }

    private var bars: [Bar] {
        if showsHandicap {
            var result = report.handicaps.categories.map {
                Bar(id: $0.category.rawValue, title: $0.category.title, value: $0.handicap)
            }
            if let penalties = report.handicaps.penalties {
                result.append(Bar(id: "penalties", title: "Penalties", value: penalties))
            }
            return result
        }
        var result = report.categories.filter { $0.shots > 0 }.map {
            Bar(id: $0.category.rawValue, title: $0.category.title, value: showsTotals ? $0.strokes : $0.per18)
        }
        // Only real penalty strokes, so a clean round has no penalties bar.
        if report.penaltyStrokes > 0 {
            let value = showsTotals ? -Double(report.penaltyStrokes) : report.penaltiesPer18
            result.append(Bar(id: "penalties", title: "Penalties", value: value))
        }
        return result
    }

    /// The bar to pick out: the biggest leak.
    private var weakestID: String? {
        showsHandicap ? report.handicaps.weakest?.category.rawValue : report.weakest?.category.rawValue
    }

    /// The x range with room either side for the value labels, which would
    /// otherwise be cut off at the ends of the longest bars.
    private var domain: ClosedRange<Double> {
        let low = min(bars.map(\.value).min() ?? 0, 0)
        let high = max(bars.map(\.value).max() ?? 0, 0)
        let pad = max((high - low) * 0.3, 0.5)
        return (low < 0 ? low - pad : -0.1)...(high > 0 ? high + pad : 0.1)
    }

    private var subtitle: String {
        if showsHandicap {
            return perRound ? "The handicap each part of your game played to this round"
                : "The handicap each part of your game plays to"
        }
        let against = "vs \(report.baseline.phrase)"
        if perRound { return "Strokes gained this round, \(against)" }
        if showsTotals { return "Strokes gained over \(report.holes) holes, \(against)" }
        return "Strokes gained per 18 holes, \(against)"
    }

    private var headline: String? {
        showsHandicap ? report.handicaps.weakest?.category.title : report.weakest?.category.title
    }

    var body: some View {
        DashboardCard(
            title: "Where you lose strokes",
            subtitle: subtitle,
            headline: headline,
            showsChevron: showsChevron
        ) {
            if report.holes == 0, report.holesWithShots == 0, let window, window != .all {
                EmptyChartText("No rounds with tracked shots \(window.phrase). Try a longer time frame.")
            } else if report.holes == 0 {
                EmptyChartText(report.holesWithShots > 0
                    ? "Couldn't follow the ball from tee to cup on any of the \(report.holesWithShots) holes with tracked shots. \(skipSummary)"
                    : "Needs rounds with shot tracking, so each shot has a lie and a distance to the pin.")
            } else {
                StrokesDisplayPicker(display: $display)
                if bars.isEmpty {
                    EmptyChartText("Not enough tracked shots yet to read a handicap for each part of the game.")
                } else {
                    Chart(bars) { bar in
                        BarMark(x: .value(showsHandicap ? "Handicap" : "Strokes", bar.value), y: .value("Part", bar.title), height: .ratio(0.6))
                            .foregroundStyle(bar.id == weakestID ? Theme.flag : Theme.fairway)
                            .cornerRadius(4)
                            .annotation(position: bar.value < 0 ? .leading : .trailing, spacing: 4) {
                                Text(showsHandicap ? handicapText(bar.value) : signed(bar.value))
                                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.ink)
                            }
                    }
                    .chartXScale(domain: domain)
                    .chartXAxis {
                        AxisMarks { _ in
                            AxisGridLine()
                            AxisValueLabel()
                        }
                    }
                    .frame(height: CGFloat(bars.count) * 36 + 24)
                }
                Text(caption)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var caption: String {
        let skipped = report.holesWithShots - report.holes
        let holes = skipped > 0
            ? "\(report.holes) of \(report.holesWithShots) holes with tracked shots could be followed tee to cup"
            : "\(report.holes) holes with tracked shots"
        let skippedText = skipped > 0 ? " \(skipSummary)" : ""
        let rounds = window.map { " \($0.phrase)" } ?? ""
        if showsHandicap {
            let overall = report.handicaps.total.map { " Overall you played to about \(handicapWithArticle($0))." } ?? ""
            return "\(holes)\(rounds).\(overall) Each bar is the handicap of a golfer who would typically do what you did there, so the highest bar is where the most strokes go. Below zero is a plus handicap. Approximate, from strokes gained tables scaled by handicap.\(skippedText)"
        }
        let total = showsTotals ? report.totalPer18 * Double(report.holes) / 18 : report.totalPer18
        let penalties = report.penaltyStrokes > 0
            ? " \(report.penaltyStrokes) penalty \(report.penaltyStrokes == 1 ? "stroke" : "strokes")."
            : " No penalty strokes."
        let reading = report.baseline == .tour
            ? "A tour pro scores 0, so bars are usually negative: the longest bar is where the most strokes go."
            : "\(report.baseline.title) scores 0: bars left of zero are strokes lost to one, and the bar furthest left is where the most strokes go."
        return "\(holes)\(rounds). \(signed(total)) in total.\(penalties) \(reading)\(skippedText)"
    }

    /// Why holes were left out, in plain words, so a data problem can be
    /// reported rather than guessed at.
    private var skipSummary: String {
        let reasons = report.skipped.prefix(3).map { "\($0.holes) because \($0.reason.explanation)" }
        var text = reasons.isEmpty ? "" : "Left out: " + reasons.joined(separator: "; ") + "."
        if !report.unknownLies.isEmpty {
            text += " Lie names not recognized: " + report.unknownLies.prefix(5).joined(separator: ", ") + "."
        }
        return text
    }
}

/// The full breakdown across rounds: strokes gained plus approach
/// proximity, putting by length, scrambling and par-type scoring.
struct StrokesDetailView: View {
    @Query(sort: \StoredRound.date, order: .reverse) private var allRounds: [StoredRound]
    /// The app-wide time frame, shared with Progress and every other page.
    @AppStorage(RoundWindow.storageKey) private var window: RoundWindow = .all
    @AppStorage(StrokesBaselineLevel.storageKey) private var baseline: StrokesBaselineLevel = .tour
    @AppStorage(StrokesDisplay.storageKey) private var display: StrokesDisplay = .strokesGained

    private var rounds: [StoredRound] {
        window.select(allRounds.filter(\.isFinished), date: \.date)
    }

    /// Per 18 when there are enough holes, else totals, as on the card.
    private func strokesText(_ gain: CategoryGain, holes: Int) -> String {
        holes < 18 ? "\(signed(gain.strokes)) over \(holes) holes" : "\(signed(gain.per18)) per 18"
    }

    private func leakTile(label: String, gain: CategoryGain?, handicap: CategoryHandicap?, holes: Int) -> StatTile {
        if display == .handicap {
            return StatTile(label: label, value: handicap?.category.title ?? "–",
                            detail: handicap.map { "Plays to \(handicapText($0.handicap))" })
        }
        return StatTile(label: label, value: gain?.category.title ?? "–",
                        detail: gain.map { strokesText($0, holes: holes) })
    }

    var body: some View {
        let report = StrokesGained.analyze(rounds.map(\.holes), against: baseline)
        ScrollView {
            VStack(spacing: 14) {
                TimeFramePicker(window: $window)

                StrokesGainedCard(report: report, window: window)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    leakTile(label: "Biggest leak", gain: report.weakest, handicap: report.handicaps.weakest, holes: report.holes)
                    leakTile(label: "Best part", gain: report.strongest, handicap: report.handicaps.strongest, holes: report.holes)
                    StatTile(label: "Scrambling", value: Format.percent(report.scrambleShare) ?? "–",
                             detail: report.scrambleChances > 0 ? "\(report.scrambles) of \(report.scrambleChances) missed greens saved" : "Par or better after a missed green")
                    StatTile(label: "3-putts", value: Format.percent(report.threePuttShare) ?? "–",
                             detail: report.puttingHoles > 0 ? "\(report.threePutts) in \(report.puttingHoles) holes" : nil)
                }
                ProximityCard(bands: report.proximity)
                PuttingBandsCard(bands: report.putting)
                ParTypeCard(scores: report.parTypes)
                Text("\(baselineNote) Driving is tee shots on par 4s and 5s; approach is everything over \(Int(StrokeCategory.shortGameYards)) yards; short game is off the green inside that. Penalties are penalty strokes: balls that finished in water, out of bounds or another penalty lie, plus a drop TrackMan didn't list when the tracked shots come up one short of the score. \(report.rounds) \(report.rounds == 1 ? "round" : "rounds") with tracked shots \(window.phrase).")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding()
        }
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle("Where you lose strokes")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: exportJSON(), preview: SharePreview("Strokes gained round data")) {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Share the round data behind these numbers")
            }
        }
    }

    private var baselineNote: String {
        let tour = "The tour baseline is an approximation of PGA Tour averages from Mark Broadie's strokes gained tables."
        let scaled = "Scratch and handicap baselines, and the handicap view, add strokes to it in proportion to handicap: about one per handicap point over a round."
        let choice = "Strokes gained is measured against \(baseline.phrase); change it in Settings."
        return "\(tour) \(scaled) \(choice)"
    }

    /// The scorecards these numbers come from, as TrackMan sent them, so a
    /// number that looks wrong can be checked shot by shot.
    private func exportJSON() -> String {
        struct ExportRound: Encodable {
            let date: Date
            let course: String?
            let tee: String?
            let grossScore: Int?
            let holes: [Scorecard.Hole]
        }
        let export = rounds.map {
            ExportRound(date: $0.date, course: $0.courseName, tee: $0.teeName, grossScore: $0.grossScore, holes: $0.holes)
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? encoder.encode(export)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }
}

private struct ProximityCard: View {
    let bands: [ProximityBand]

    var body: some View {
        DashboardCard(title: "Approach proximity", subtitle: "Median distance to the pin after the shot", headline: nil, showsChevron: false) {
            if bands.isEmpty {
                EmptyChartText("No tracked approach shots yet.")
            } else {
                Chart(bands) { band in
                    BarMark(x: .value("Feet", band.medianFeet), y: .value("From", band.label), height: .ratio(0.6))
                        .foregroundStyle(Theme.fairway)
                        .cornerRadius(4)
                        .annotation(position: .trailing, spacing: 4) {
                            Text("\(Int(band.medianFeet.rounded())) ft · \(Format.percent(band.greenShare) ?? "") greens")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                }
                .chartXAxisLabel("feet from the pin")
                .frame(height: CGFloat(bands.count) * 36 + 30)
            }
        }
    }
}

private struct PuttingBandsCard: View {
    let bands: [PuttBand]

    var body: some View {
        DashboardCard(title: "Putting by first-putt length", subtitle: "Average putts, one-putts and three-putts", headline: nil, showsChevron: false) {
            if bands.isEmpty {
                EmptyChartText("Needs holes where TrackMan knows where the ball finished on the green.")
            } else {
                VStack(spacing: 8) {
                    ForEach(bands) { band in
                        HStack {
                            Text(band.label).font(.subheadline).foregroundStyle(Theme.ink)
                            Spacer()
                            Text(band.averagePutts.formatted(.number.precision(.fractionLength(2))))
                                .font(Theme.score(.body)).foregroundStyle(Theme.pine)
                                .frame(width: 44, alignment: .trailing)
                            Text("1-putt \(Format.percent(band.oneShare) ?? "")")
                                .font(.caption).foregroundStyle(.secondary)
                                .frame(width: 76, alignment: .trailing)
                            Text("3-putt \(Format.percent(band.threeShare) ?? "")")
                                .font(.caption).foregroundStyle(band.threeShare > 0.1 ? Theme.flag : .secondary)
                                .frame(width: 76, alignment: .trailing)
                        }
                    }
                    Text("\(bands.map(\.holes).reduce(0, +)) holes").font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

private struct ParTypeCard: View {
    let scores: [ParTypeScore]

    var body: some View {
        DashboardCard(title: "Scoring by par", subtitle: "Average over par on each type of hole", headline: nil, showsChevron: false) {
            if scores.isEmpty {
                EmptyChartText("No hole scores yet.")
            } else {
                HStack {
                    ForEach(scores) { score in
                        VStack(spacing: 2) {
                            Text(signed(score.averageToPar).replacingOccurrences(of: "−", with: "-"))
                                .font(Theme.score(.title2)).foregroundStyle(Theme.ink)
                            Text("Par \(score.par)s").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            Text("\(score.holes) holes").font(.caption2).foregroundStyle(.tertiary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }
}
