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
                    ? "Couldn't follow the ball from tee to cup on any of the \(report.holesWithShots) holes with tracked shots. \(report.skipSummary)"
                    : "Needs rounds with shot tracking, so each shot has a lie and a distance to the pin.")
            } else {
                StrokesDisplayPicker(display: $display)
                if bars.isEmpty {
                    EmptyChartText("Not enough tracked shots yet to read a handicap for each part of the game.")
                } else {
                    DivergingBars(rows: bars.map { bar in
                        DivergingBars.Row(id: bar.id, title: bar.title, value: bar.value,
                                          valueText: showsHandicap ? handicapText(bar.value) : signed(bar.value),
                                          highlighted: bar.id == weakestID)
                    })
                }
                Text(caption)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// One line on what the bars add up to and how many holes are behind
    /// them. How the numbers are worked out is on the pages the card opens.
    private var caption: String {
        let count = report.holesWithShots > report.holes
            ? "\(report.holes) of \(report.holesWithShots)" : "\(report.holes)"
        let holes = "\(count) tracked \(report.holesWithShots == 1 ? "hole" : "holes")"
        if showsHandicap {
            guard let overall = report.handicaps.total else { return "From \(holes)." }
            return "About \(handicapWithArticle(overall)) overall, from \(holes)."
        }
        let total = showsTotals ? report.totalPer18 * Double(report.holes) / 18 : report.totalPer18
        return "\(signed(total)) in total, from \(holes)."
    }
}

private extension StrokesReport {
    /// Why holes were left out, in plain words, so a data problem can be
    /// reported rather than guessed at.
    var skipSummary: String {
        let reasons = skipped.prefix(3).map { "\($0.holes) because \($0.reason.explanation)" }
        var text = reasons.isEmpty ? "" : "Left out: " + reasons.joined(separator: "; ") + "."
        if !unknownLies.isEmpty {
            text += " Lie names not recognized: " + unknownLies.prefix(5).joined(separator: ", ") + "."
        }
        return text
    }

    /// The small print kept off the card: what the handicaps allow for, and
    /// any holes left out. Empty when there's nothing to say.
    func notes(for display: StrokesDisplay) -> String {
        var notes: [String] = []
        if display == .handicap {
            notes.append(handicaps.courseAdjusted
                ? "Handicaps allow for how hard each course plays, and for a typical round running about 3 over a handicap."
                : "Handicaps come from hole length alone, so they read high on hard courses.")
        }
        if measuredHoles > 0 {
            notes.append(measuredHoles == holes
                ? "Every shot is placed from TrackMan's own positions."
                : "Shots are placed from TrackMan's own positions on \(measuredHoles) of \(holes) holes, and estimated from how far each ball went on the rest.")
        }
        if holesWithShots > holes, !skipSummary.isEmpty { notes.append(skipSummary) }
        return notes.joined(separator: " ")
    }
}

/// Horizontal bars either side of zero, one row per item, with the name in
/// a column on the left and the value at the end of the bar. Laid out row
/// by row, so each name sits level with its own bar.
struct DivergingBars: View {
    struct Row: Identifiable {
        let id: String
        let title: String
        let value: Double
        let valueText: String
        var highlighted = false
    }

    let rows: [Row]
    var labelWidth: CGFloat = 88

    private let rowHeight: CGFloat = 28
    private let barHeight: CGFloat = 16

    /// The value range, with room either side for the value labels, which
    /// would otherwise be cut off at the ends of the longest bars.
    private var domain: ClosedRange<Double> {
        let low = min(rows.map(\.value).min() ?? 0, 0)
        let high = max(rows.map(\.value).max() ?? 0, 0)
        let pad = max((high - low) * 0.35, 0.5)
        return (low < 0 ? low - pad : -0.1)...(high > 0 ? high + pad : 0.1)
    }

    var body: some View {
        VStack(spacing: 6) {
            ForEach(rows) { row in
                HStack(spacing: 8) {
                    Text(row.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(width: labelWidth, alignment: .leading)
                    GeometryReader { geo in
                        track(row, width: geo.size.width)
                    }
                    .frame(height: rowHeight)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.title)
                .accessibilityValue(row.valueText.replacingOccurrences(of: "−", with: "minus "))
            }
        }
    }

    private func track(_ row: Row, width: CGFloat) -> some View {
        let span = domain.upperBound - domain.lowerBound
        func x(_ value: Double) -> CGFloat { CGFloat((value - domain.lowerBound) / span) * width }
        let zero = x(0)
        let end = x(row.value)
        let left = min(zero, end)
        let right = max(zero, end)
        return ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(Theme.ink.opacity(0.25))
                .frame(width: 1, height: rowHeight)
                .offset(x: zero)
            RoundedRectangle(cornerRadius: 4)
                .fill(row.highlighted ? Theme.flag : Theme.fairway)
                .frame(width: max(right - left, 2), height: barHeight)
                .offset(x: left, y: (rowHeight - barHeight) / 2)
            // The value just past the end of the bar, level with it.
            Group {
                if row.value < 0 {
                    Text(row.valueText)
                        .frame(width: max(left - 4, 0), height: rowHeight, alignment: .trailing)
                } else {
                    Text(row.valueText)
                        .frame(width: max(width - right - 4, 0), height: rowHeight, alignment: .leading)
                        .offset(x: right + 4)
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .lineLimit(1)
        }
        .frame(width: width, height: rowHeight, alignment: .topLeading)
    }
}

/// Strokes gained for one part of the game, split by how far from the pin
/// each shot started: which approach distances, chip lengths or putt
/// lengths cost the most.
struct StrokesByDistanceCard: View {
    let report: StrokesReport
    /// One round shows its own totals; many rounds show a per-18 average.
    var perRound = false
    @State private var picked: StrokeCategory?

    private var showsTotals: Bool { perRound || report.holes < 18 }

    private var available: [StrokeCategory] {
        StrokeCategory.allCases.filter { !report.distances($0).isEmpty }
    }

    /// The part picked, else the biggest leak, else the first with shots.
    private var category: StrokeCategory? {
        if let picked, available.contains(picked) { return picked }
        if let weakest = report.weakest?.category, available.contains(weakest) { return weakest }
        return available.first
    }

    private var ranges: [DistanceGain] { category.map { report.distances($0) } ?? [] }

    private func value(_ range: DistanceGain) -> Double { showsTotals ? range.strokes : range.per18 }

    /// The range losing the most, when any range loses strokes at all.
    private var worst: DistanceGain? {
        ranges.filter { value($0) < 0 }.min { value($0) < value($1) }
    }

    private var subtitle: String {
        let against = "vs \(report.baseline.phrase)"
        if perRound { return "Strokes gained by starting distance this round, \(against)" }
        if showsTotals { return "Strokes gained by starting distance over \(report.holes) holes, \(against)" }
        return "Strokes gained by starting distance per 18 holes, \(against)"
    }

    var body: some View {
        DashboardCard(title: "By distance", subtitle: subtitle, headline: worst?.label, showsChevron: false) {
            if available.isEmpty {
                EmptyChartText("Needs holes that could be followed tee to cup.")
            } else {
                Picker("Part of the game", selection: Binding(get: { category ?? .approach }, set: { picked = $0 })) {
                    ForEach(available) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)

                DivergingBars(rows: ranges.map { range in
                    DivergingBars.Row(id: range.id, title: range.label, value: value(range),
                                      valueText: signed(value(range)), highlighted: range.id == worst?.id)
                })

                VStack(spacing: 6) {
                    HStack {
                        Text("From").frame(maxWidth: .infinity, alignment: .leading)
                        Text("Shots").frame(width: 52, alignment: .trailing)
                        Text("Per shot").frame(width: 72, alignment: .trailing)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    ForEach(ranges) { range in
                        HStack {
                            Text(range.label).frame(maxWidth: .infinity, alignment: .leading)
                                .foregroundStyle(Theme.ink)
                            Text("\(range.shots)").frame(width: 52, alignment: .trailing)
                                .foregroundStyle(.secondary)
                            Text(perShotText(range.perShot))
                                .frame(width: 72, alignment: .trailing)
                                .foregroundStyle(range.id == worst?.id ? Theme.flag : Theme.pine)
                        }
                        .font(.subheadline.monospacedDigit())
                    }
                }
                .padding(.top, 4)

                Text(caption)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Two places, as per-shot numbers are small: "+0.12", "−0.35".
    private func perShotText(_ value: Double) -> String {
        let text = abs(value).formatted(.number.precision(.fractionLength(2)))
        return value >= 0 ? "+\(text)" : "−\(text)"
    }

    private var caption: String {
        guard let category else { return "" }
        let measure: String
        switch category {
        case .driving: measure = "Tee shots are grouped by hole length."
        case .putting: measure = "Every putt is grouped by its own length, not just the first putt on the hole."
        default: measure = "Each shot is grouped by how far it was from the pin before it was hit."
        }
        let few = ranges.contains { $0.shots < 5 } ? " Ranges with only a few shots swing a lot from round to round." : ""
        return "\(category.blurb). \(measure) Per shot is the average strokes gained on one shot from that range.\(few)"
    }
}

/// One round's strokes gained, by part of the game and then by distance.
struct RoundStrokesView: View {
    let report: StrokesReport
    let title: String
    @AppStorage(StrokesDisplay.storageKey) private var display: StrokesDisplay = .strokesGained

    var body: some View {
        let notes = report.notes(for: display)
        ScrollView {
            VStack(spacing: 14) {
                StrokesGainedCard(report: report, perRound: true)
                StrokesByDistanceCard(report: report, perRound: true)
                if !notes.isEmpty {
                    Text(notes)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding()
        }
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The full breakdown across rounds: strokes gained plus approach
/// proximity, putting by length, scrambling and par-type scoring.
struct StrokesDetailView: View {
    @Query(sort: \StoredRound.date, order: .reverse) private var allRounds: [StoredRound]
    @Query(sort: \StoredHandicap.date) private var history: [StoredHandicap]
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
        let report = StrokesGained.analyze(rounds.map(\.holes), against: baseline,
                                           courses: rounds.courseDifficulties(history: history))
        ScrollView {
            VStack(spacing: 14) {
                TimeFramePicker(window: $window)

                StrokesGainedCard(report: report, window: window)
                StrokesByDistanceCard(report: report)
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
                Text("\(baselineNote) Driving is tee shots on par 4s and 5s; approach is everything over \(Int(StrokeCategory.shortGameYards)) yards; short game is off the green inside that. Penalties are penalty strokes: balls that finished in water, out of bounds or another penalty lie, plus a drop TrackMan didn't list when the tracked shots come up one short of the score. \(report.rounds) \(report.rounds == 1 ? "round" : "rounds") with tracked shots \(window.phrase). \(report.notes(for: display))")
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
