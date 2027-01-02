import SwiftData
import SwiftUI
import TrackManKit

/// The Rounds tab.
struct RoundsView: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var router: TabRouter
    @Environment(\.modelContext) private var context
    @ObservedObject var sync: SyncService

    var body: some View {
        NavigationStack {
            RoundsListView()
                .refreshable { await sync.sync(session: session, context: context) }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            // Over sample data, your own golf replaces it.
                            if session.isDemo { router.addGolf() } else { router.addingRound = true }
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("Add a round")
                    }
                }
                .settingsButton()
                .tabRoot()
        }
    }
}

/// Every finished round, newest first, with scoring averages on top.
struct RoundsListView: View {
    @EnvironmentObject private var session: AppSession
    @Query(sort: \StoredRound.date, order: .reverse) private var allRounds: [StoredRound]
    @Query(sort: \StoredHandicap.date) private var history: [StoredHandicap]
    @Query private var stars: [StoredStar]
    @State private var starredOnly = false

    private var rounds: [StoredRound] { allRounds.filter(\.isFinished) }

    private var eighteens: [Int] { rounds.filter { $0.holesPlayed == 18 }.compactMap(\.grossScore) }
    private var nines: [Int] { rounds.filter { $0.holesPlayed == 9 }.compactMap(\.grossScore) }

    private struct MonthGroup: Identifiable {
        let month: Date
        let rounds: [StoredRound]
        var id: Date { month }
    }

    /// Rounds grouped by month, newest month first.
    private func months(of rounds: [StoredRound]) -> [MonthGroup] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: rounds) { calendar.dateInterval(of: .month, for: $0.date)?.start ?? $0.date }
        return grouped.keys.sorted(by: >).map { MonthGroup(month: $0, rounds: grouped[$0] ?? []) }
    }

    var body: some View {
            let handicapStatuses = HandicapRounds.statuses(rounds: rounds, history: history)
            let starred = stars.itemIDs
            let months = self.months(of: starredOnly ? rounds.filter { starred.contains($0.id) } : rounds)
            List {
                if session.isDemo {
                    Section {
                        SampleDataBanner()
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }
                Section {
                    TileGrid {
                        StatTile(label: "Rounds", value: "\(rounds.count)",
                                 detail: "\(eighteens.count) of 18, \(nines.count) of 9")
                        StatTile(label: "Best score", value: eighteens.min().map { "\($0)" } ?? "–",
                                 detail: nines.min().map { "Best 9: \($0)" } ?? "18 holes")
                        StatTile(label: "18-hole average", value: average(eighteens) ?? "–",
                                 detail: eighteens.isEmpty ? "No 18-hole rounds" : "\(eighteens.count) rounds")
                        StatTile(label: "9-hole average", value: average(nines) ?? "–",
                                 detail: nines.isEmpty ? "No 9-hole rounds" : "\(nines.count) rounds")
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
                if rounds.isEmpty {
                    NoDataHint(trackMan: "No finished rounds yet. Rounds count when TrackMan marks them complete or when you play a full 9 or 18.",
                               files: "No finished rounds yet. Import a CSV of your rounds or holes. Rounds count when you play a full 9 or 18.", offersRound: true)
                } else {
                    // The averages above are always every round's.
                    Section {
                        StarFilterPicker(starredOnly: $starredOnly)
                    }
                    if months.isEmpty {
                        Text("No starred rounds yet. Swipe right on a round, or open it and tap the star.")
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(months) { group in
                    Section(group.month.formatted(.dateTime.month(.wide).year())) {
                        ForEach(group.rounds) { round in
                            // By value, so taking a star off on the round's
                            // page doesn't close it when its row leaves the list.
                            NavigationLink(value: round) {
                                RoundRow(round: round, handicapStatus: handicapStatuses[round.id],
                                         isStarred: starred.contains(round.id))
                            }
                            .starSwipe(round.id, isStarred: starred.contains(round.id))
                        }
                    }
                }
            }
            .navigationDestination(for: StoredRound.self) { RoundDetailView(round: $0) }
            .scrollContentBackground(.hidden)
            .background(Theme.ground.ignoresSafeArea())
            .navigationTitle("Rounds")
    }

    private func average(_ scores: [Int]) -> String? {
        guard !scores.isEmpty else { return nil }
        return (Double(scores.reduce(0, +)) / Double(scores.count)).formatted(.number.precision(.fractionLength(1)))
    }
}

struct RoundRow: View {
    let round: StoredRound
    /// Whether the round counts toward the current handicap; nil when that isn't known.
    var handicapStatus: HandicapRounds.Status? = nil
    var isStarred = false

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text("\(ActivityKind.round.glyph) \(round.courseName ?? "Course round")").foregroundStyle(Theme.ink)
                    if isStarred { StarMark() }
                }
                Text([round.date.formatted(.dateTime.weekday().month().day()), round.holesPlayed.map { "\($0) holes" },
                      round.yardageLabel, round.teeName.map { "\($0) tees" }]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if round.courseHandicap != nil || handicapStatus != nil {
                    HStack(spacing: 8) {
                        if let course = round.courseHandicap {
                            Text("Course hcp \(Format.handicap(course))")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        if let handicapStatus {
                            HandicapStatusBadge(status: handicapStatus)
                        }
                    }
                    .padding(.top, 2)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text(round.grossScore.map { "\($0)" } ?? "–").font(Theme.score(.title2)).foregroundStyle(Theme.pine)
                if let toPar = round.toParLabel {
                    Text(toPar).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// "Counted" or "Not counted" for the handicap, with the score differential
/// when TrackMan rated the round.
struct HandicapStatusBadge: View {
    let status: HandicapRounds.Status

    var body: some View {
        switch status {
        case .counted(let differential):
            badge("Counted", differential, icon: "checkmark.seal.fill", tint: Theme.pine)
        case .notCounted(let differential):
            badge("Not counted", differential, icon: "minus.circle", tint: .secondary)
        }
    }

    private func badge(_ title: String, _ differential: Double?, icon: String, tint: Color) -> some View {
        let number = differential?.formatted(.number.precision(.fractionLength(1)))
        return HStack(spacing: 4) {
            Image(systemName: icon)
            Text(number.map { "\(title) · diff \($0)" } ?? title)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(tint)
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(tint.opacity(0.12), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) toward handicap" + (number.map { ", differential \($0)" } ?? ""))
    }
}

extension HandicapRounds {
    /// Counted or not in the current handicap for each finished round, from the stored handicap history.
    static func statuses(rounds: [StoredRound], history: [StoredHandicap]) -> [String: Status] {
        statuses(rounds: rounds.filter(\.isFinished).map { Round(id: $0.id, date: $0.date, toPar: $0.toPar,
                                                               holesPlayed: $0.holesPlayed, courseHandicap: $0.courseHandicap) },
                 updates: history.map { Update(id: $0.id, date: $0.date, scoreDifferential: $0.scoreDifferential,
                                       isInAverage: $0.isInAverage, previousHandicap: $0.previous) })
    }
}

/// One round: the score, the key stats and the scorecard.
struct RoundDetailView: View {
    let round: StoredRound
    @AppStorage(StrokesBaselineLevel.storageKey) private var baseline: StrokesBaselineLevel = .tour
    @Query(sort: \StoredHandicap.date) private var history: [StoredHandicap]

    private var fairways: String? {
        guard let hit = round.fairwaysHit else { return nil }
        let total = hit + (round.fairwaysLeft ?? 0) + (round.fairwaysRight ?? 0)
        return total > 0 ? "\(hit) of \(total)" : nil
    }

    private var greens: String? {
        guard let gir = round.greensInRegulation, let holes = round.holesPlayed, holes > 0 else { return nil }
        return "\(gir) of \(holes)"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                header
                ChallengeFriendsButton(round: round)
                if round.isFinished {
                    CourseSummaryCard(round: round)
                    RoundSummaryCard(round: round)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    StatTile(label: "Putts", value: round.putts.map { "\($0)" } ?? "–",
                             detail: perHole(round.putts).map { "\($0) per hole" })
                    StatTile(label: "Fairways", value: fairways ?? "–",
                             detail: fairwayMisses)
                    StatTile(label: "Greens in reg", value: greens ?? "–", detail: nil)
                    StatTile(label: "Drive", value: Format.yards(round.driveAverageMeters.map(Units.yards(fromMeters:))) ?? "–",
                             detail: Format.yards(round.driveMaxMeters.map(Units.yards(fromMeters:))).map { "Longest \($0)" })
                }
                ScoringMixCard(round: round)
                // Refreshing can't load holes the player's file or form didn't have.
                if !CSVImporter.isImported(round.id) || !RoundMetrics.nines(round.holes).isEmpty {
                    ScorecardView(holes: round.holes)
                }
                // Your round first, then the coach.
                AskCoachButton(subject: .round(round))
                let strokes = StrokesGained.analyze([round.holes], against: baseline,
                                                    courses: [round.courseDifficulty(history: history)])
                if strokes.holes > 0 {
                    NavigationLink {
                        RoundStrokesView(report: strokes, title: round.courseName ?? "Round")
                    } label: {
                        StrokesGainedCard(report: strokes, perRound: true, showsChevron: true)
                    }
                    .buttonStyle(.plain)
                }
                roundStrikes
                HoleListCard(holes: round.holes, courseName: round.courseName, teeName: round.teeName,
                             playedOn: round.date)
            }
            .padding()
        }
        .background(Theme.ground.ignoresSafeArea())
        .refreshesFromTrackMan()
        .navigationTitle(round.courseName ?? "Round")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if TypedRound.isTyped(round.id) {
                ToolbarItem(placement: .topBarTrailing) { EditRoundButton(round: round) }
            }
            if round.isFinished {
                ToolbarItem(placement: .topBarTrailing) {
                    StarButton(itemID: round.id)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    ShareToFeedButton(subject: .round(round))
                }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text(round.courseName ?? "Course round").font(Theme.display(.title2)).foregroundStyle(Theme.ink)
                Text([round.date.formatted(.dateTime.weekday(.wide).month().day().year()),
                      round.teeName.map { "\($0) tees" },
                      round.holesPlayed.map { "\($0) holes" },
                      round.yardageLabel].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let hcp = round.courseHandicap {
                    Text("Course handicap \(Format.handicap(hcp))\(round.netScore.map { " · net \($0)" } ?? "")")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text(round.grossScore.map { "\($0)" } ?? "–").font(Theme.score(.largeTitle)).foregroundStyle(Theme.pine)
                if let toPar = round.toParLabel {
                    Text(toPar).font(Theme.score(.title3)).foregroundStyle(Theme.ink)
                }
            }
        }
        .padding()
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
    }

    /// The round's strikes on the face, or a plain note when TrackMan sent
    /// none, which is common on the course.
    @ViewBuilder private var roundStrikes: some View {
        let shots = round.holes.flatMap { $0.shots ?? [] }.filter { !BagMetrics.isPutter($0.club ?? "") }
        let strikes = shots.compactMap { shot in shot.strike.map { (club: shot.club ?? "Unknown", strike: $0) } }
        if !strikes.isEmpty {
            StrikeSpreadCard(strikes: strikes, subtitle: "\(strikes.count) of \(shots.count) full shots had a strike location")
        } else if shots.contains(where: { $0.measurement != nil }) {
            Text("No strike locations for this round. TrackMan didn't record where the ball met the face on these shots.")
                .font(.footnote).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
        }
    }

    private var fairwayMisses: String? {
        guard let left = round.fairwaysLeft, let right = round.fairwaysRight, left + right > 0 else { return nil }
        return "Missed \(left) left, \(right) right"
    }

    private func perHole(_ value: Int?) -> String? {
        guard let value, let holes = round.holesPlayed, holes > 0 else { return nil }
        return (Double(value) / Double(holes)).formatted(.number.precision(.fractionLength(1)))
    }
}

/// Every hole as a tappable row, opening that hole's shots.
struct HoleListCard: View {
    let holes: [Scorecard.Hole]
    let courseName: String?
    var teeName: String?
    let playedOn: Date
    @EnvironmentObject private var social: SocialSession

    private var sorted: [Scorecard.Hole] { holes.sorted { ($0.holeNumber ?? 0) < ($1.holeNumber ?? 0) } }

    var body: some View {
        if !holes.isEmpty {
            card
                // Fetch the course's mapped shapes now, so the hole maps
                // have them by the time a hole is opened.
                .task(id: courseName) {
                    guard let profile = CourseProfile(courseName: courseName, teeName: teeName, holes: holes) else { return }
                    await CourseShapesStore.shared.fetchIfNeeded(profile, client: social.client)
                }
        }
    }

    private var card: some View {
        DashboardCard(title: "Holes", subtitle: "Tap a hole to see its shots", headline: nil, showsChevron: false) {
            VStack(spacing: 0) {
                ForEach(Array(sorted.enumerated()), id: \.offset) { index, hole in
                    NavigationLink {
                        HoleDetailView(hole: hole, courseName: courseName, playedOn: playedOn)
                    } label: {
                        HStack(spacing: 12) {
                            Text("\(hole.holeNumber ?? index + 1)")
                                .font(.subheadline.weight(.bold)).monospacedDigit()
                                .frame(width: 26, alignment: .leading)
                            Text("Par \(hole.par.map { "\($0)" } ?? "–")").font(.subheadline).foregroundStyle(.secondary)
                            if let yards = hole.distance.map({ Int(Units.yards(fromMeters: $0).rounded()) }) {
                                Text("\(yards) yd").font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(hole.shots?.count ?? 0) shots").font(.caption).foregroundStyle(.tertiary)
                            Text(hole.grossScore.map { "\($0)" } ?? "–")
                                .font(Theme.score(.title3)).foregroundStyle(Theme.ink)
                                .frame(width: 28, alignment: .trailing)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("hole-\(hole.holeNumber ?? index + 1)")
                    if index < sorted.count - 1 { Divider() }
                }
            }
        }
    }
}

/// Birdies, pars, bogeys and worse as one stacked bar.
struct ScoringMixCard: View {
    let round: StoredRound

    private struct Part: Identifiable {
        let label: String
        let count: Int
        let color: Color
        var id: String { label }
    }

    private var parts: [Part] {
        [
            Part(label: "Eagle+", count: round.eagles ?? 0, color: Theme.flag),
            Part(label: "Birdie", count: round.birdies ?? 0, color: Theme.flag.opacity(0.7)),
            Part(label: "Par", count: round.pars ?? 0, color: Theme.pine),
            Part(label: "Bogey", count: round.bogeys ?? 0, color: Theme.fairway),
            Part(label: "Double", count: round.doubleBogeys ?? 0, color: Theme.ink.opacity(0.45)),
            Part(label: "Triple+", count: round.triplesOrWorse ?? 0, color: Theme.ink.opacity(0.7)),
        ].filter { $0.count > 0 }
    }

    var body: some View {
        let total = parts.map(\.count).reduce(0, +)
        if total > 0 {
            DashboardCard(title: "Scoring", subtitle: "Holes by result", headline: nil, showsChevron: false) {
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        ForEach(parts) { part in
                            part.color.frame(width: max(0, geo.size.width * Double(part.count) / Double(total) - 2))
                        }
                    }
                }
                .frame(height: 14)
                .clipShape(Capsule())
                HStack {
                    ForEach(parts) { part in
                        VStack(spacing: 0) {
                            Text("\(part.count)").font(Theme.score(.title3)).foregroundStyle(Theme.ink)
                            Text(part.label).font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }
}

/// A printed-style scorecard, one block per nine. Birdies are circled and
/// bogeys boxed, as on a paper card.
struct ScorecardView: View {
    let holes: [Scorecard.Hole]

    var body: some View {
        let nines = RoundMetrics.nines(holes)
        DashboardCard(title: "Scorecard", subtitle: nines.isEmpty ? "Pull down to refresh to load hole scores." : "Circles are under par, boxes over", headline: nil, showsChevron: false) {
            ForEach(Array(nines.enumerated()), id: \.offset) { index, nine in
                NineGrid(holes: nine, totalLabel: nines.count == 2 ? (index == 0 ? "Out" : "In") : "Tot")
            }
            if nines.count == 2 {
                HStack {
                    Text("Total").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("Par \(RoundMetrics.total(holes, \.par) ?? 0)").foregroundStyle(.secondary)
                    Text("\(RoundMetrics.total(holes, \.grossScore) ?? 0)").font(Theme.score(.title3)).foregroundStyle(Theme.pine)
                }
            }
        }
    }

    private struct NineGrid: View {
        let holes: [Scorecard.Hole]
        let totalLabel: String

        var body: some View {
            Grid(horizontalSpacing: 0, verticalSpacing: 6) {
                GridRow {
                    rowLabel("Hole")
                    ForEach(holes.indices, id: \.self) { i in cell(holes[i].holeNumber.map { "\($0)" }, bold: true) }
                    cell(totalLabel, bold: true)
                }
                GridRow {
                    rowLabel("Yds")
                    ForEach(holes.indices, id: \.self) { i in
                        cell(holes[i].distance.map { "\(Int(Units.yards(fromMeters: $0).rounded()))" }, small: true)
                    }
                    cell(nil)
                }
                GridRow {
                    rowLabel("Par")
                    ForEach(holes.indices, id: \.self) { i in cell(holes[i].par.map { "\($0)" }) }
                    cell(RoundMetrics.total(holes, \.par).map { "\($0)" })
                }
                Divider().gridCellUnsizedAxes(.horizontal)
                GridRow {
                    rowLabel("Score")
                    ForEach(holes.indices, id: \.self) { i in ScoreMark(hole: holes[i]) }
                    cell(RoundMetrics.total(holes, \.grossScore).map { "\($0)" }, bold: true)
                }
                GridRow {
                    rowLabel("Putts")
                    ForEach(holes.indices, id: \.self) { i in cell(holes[i].putts.map { "\($0)" }, small: true) }
                    cell(RoundMetrics.total(holes, \.putts).map { "\($0)" }, small: true)
                }
            }
            .padding(.vertical, 6)
        }

        private func rowLabel(_ text: String) -> some View {
            Text(text).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                .frame(width: 38, alignment: .leading)
        }

        private func cell(_ text: String?, bold: Bool = false, small: Bool = false) -> some View {
            Text(text ?? "")
                .font(small ? .caption2 : (bold ? .footnote.weight(.bold) : .footnote))
                .monospacedDigit()
                .foregroundStyle(small ? Color.secondary : Theme.ink)
                .frame(maxWidth: .infinity)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    struct ScoreMark: View {
        let hole: Scorecard.Hole

        var body: some View {
            let result = RoundMetrics.result(score: hole.grossScore, par: hole.par)
            Text(hole.grossScore.map { "\($0)" } ?? "–")
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
                .frame(width: 24, height: 24)
                .overlay {
                    switch result {
                    case .eagleOrBetter:
                        Circle().strokeBorder(Theme.flag, lineWidth: 1.5).padding(-3)
                            .overlay(Circle().strokeBorder(Theme.flag, lineWidth: 1.5))
                    case .birdie:
                        Circle().strokeBorder(Theme.flag, lineWidth: 1.5)
                    case .bogey:
                        Rectangle().strokeBorder(Theme.ink.opacity(0.5), lineWidth: 1)
                    case .doubleOrWorse:
                        Rectangle().strokeBorder(Theme.ink.opacity(0.5), lineWidth: 1).padding(-3)
                            .overlay(Rectangle().strokeBorder(Theme.ink.opacity(0.5), lineWidth: 1))
                    case .par, .none:
                        EmptyView()
                    }
                }
                .frame(maxWidth: .infinity)
        }
    }
}

/// Everything logged on one day: rounds, practice sessions, and shots by club.
struct DayDetailView: View {
    let day: Date
    @Query private var activities: [StoredActivity]
    @Query private var rounds: [StoredRound]
    @Query private var shots: [StoredShot]
    /// Every round and the handicap history, to tell whether this day's rounds count.
    @Query(sort: \StoredRound.date) private var allRounds: [StoredRound]
    @Query(sort: \StoredHandicap.date) private var history: [StoredHandicap]
    @Query private var stars: [StoredStar]
    @State private var showDeepDive = false

    init(day: Date) {
        let start = Calendar.current.startOfDay(for: day)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start
        self.day = start
        _activities = Query(filter: #Predicate<StoredActivity> { $0.roundID == nil && $0.date >= start && $0.date < end }, sort: \StoredActivity.date)
        _rounds = Query(filter: #Predicate<StoredRound> { $0.date >= start && $0.date < end }, sort: \StoredRound.date)
        _shots = Query(filter: #Predicate<StoredShot> { $0.date >= start && $0.date < end }, sort: \StoredShot.date)
    }

    private var sessions: [StoredActivity] { activities.filter { ($0.strokeCount ?? 0) > 0 } }
    private var finishedRounds: [StoredRound] { rounds.filter(\.isFinished) }
    private var swings: Int { HomeMetrics.totalSwings(activities.map(\.sample) + rounds.compactMap(\.swingSample)) }
    private var clubs: [ClubLine] { ClubMetrics.lines(shots.map(\.sample)) }

    var body: some View {
        let starred = stars.itemIDs
        List {
            Section {
                TileGrid {
                    StatTile(label: "Swings", value: swings.formatted(), detail: "Putting not counted")
                    StatTile(label: "Sessions", value: "\(sessions.count)",
                             detail: finishedRounds.isEmpty ? "No rounds" : "\(finishedRounds.count) \(finishedRounds.count == 1 ? "round" : "rounds")")
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            if !finishedRounds.isEmpty {
                let handicapStatuses = HandicapRounds.statuses(rounds: allRounds, history: history)
                Section("Rounds") {
                    ForEach(finishedRounds) { round in
                        NavigationLink {
                            RoundDetailView(round: round)
                        } label: {
                            RoundRow(round: round, handicapStatus: handicapStatuses[round.id],
                                     isStarred: starred.contains(round.id))
                        }
                    }
                }
            }
            if !sessions.isEmpty {
                Section("Practice sessions") {
                    ForEach(sessions) { session in
                        // Every session opens, even before its shots sync:
                        // its page says so and can refresh in place.
                        NavigationLink(value: PracticeSessionRoute(activityID: session.id)) {
                            SessionRowLabel(session: session, isStarred: starred.contains(session.id))
                        }
                    }
                }
            }
            if !clubs.isEmpty {
                Section {
                    ForEach(clubs) { line in
                        HStack {
                            Text(ClubMetrics.label(line.club))
                            Spacer()
                            Text("\(line.shots)").monospacedDigit().foregroundStyle(.secondary).frame(width: 36, alignment: .trailing)
                            Text(Format.yards(line.carryYards) ?? "–").monospacedDigit().frame(width: 64, alignment: .trailing)
                            Text(Format.mph(line.ballSpeedMph) ?? "–").monospacedDigit().foregroundStyle(.secondary).frame(width: 68, alignment: .trailing)
                        }
                    }
                } header: {
                    HStack {
                        Text("Clubs")
                        Spacer()
                        Text("Shots · Carry · Ball speed")
                    }
                } footer: {
                    Text("Averages from practice shots that day.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.ground.ignoresSafeArea())
        .refreshesFromTrackMan()
        .navigationTitle(day.formatted(.dateTime.weekday(.wide).month().day()))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !shots.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Analyze") { showDeepDive = true }
                }
            }
        }
        .fullScreenCover(isPresented: $showDeepDive) {
            DeepDiveFlow(preselected: Set(sessions.filter(\.shotsFetched).map(\.id)))
                .themed()
        }
    }
}

/// A practice session's kind, time and shot count.
struct SessionRowLabel: View {
    let session: StoredActivity
    var isStarred = false

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text("\(ActivityKind.practice.glyph) \(session.label)")
                    if isStarred { StarMark() }
                }
                Text(session.date, format: .dateTime.hour().minute())
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(session.strokeCount ?? 0) shots").monospacedDigit().foregroundStyle(.secondary)
        }
    }
}

/// One hole: the result and every shot TrackMan recorded on it.
struct HoleDetailView: View {
    let hole: Scorecard.Hole
    let courseName: String?
    let playedOn: Date
    @ObservedObject private var shapes = CourseShapesStore.shared

    private var shots: [Scorecard.HoleShot] {
        (hole.shots ?? []).sorted { ($0.shotNumber ?? 0) < ($1.shotNumber ?? 0) }
    }

    var body: some View {
        List {
            Section {
                TileGrid {
                    StatTile(label: "Score", value: hole.grossScore.map { "\($0)" } ?? "–", detail: resultLabel)
                    StatTile(label: "Par", value: hole.par.map { "\($0)" } ?? "–",
                             detail: [hole.distance.map { "\(Int(Units.yards(fromMeters: $0).rounded())) yd" },
                                      hole.strokeIndex.map { "Hcp \($0)" }].compactMap { $0 }.joined(separator: " · "))
                    StatTile(label: "Putts", value: hole.putts.map { "\($0)" } ?? "–", detail: nil)
                    StatTile(label: "Green in reg", value: hole.greenInRegulation.map { $0 ? "Yes" : "No" } ?? "–", detail: nil)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            if let layout = HoleMap.layout(for: hole) {
                let course = shapes.shapes(forCourse: courseName)
                Section {
                    HoleMapSwitcher(layout: layout,
                                    overlay: course.flatMap {
                                        HoleOverlayBuilder.overlay(holeNumber: hole.holeNumber, par: hole.par,
                                                                   lengthYards: layout.lengthYards, shapes: $0)
                                    },
                                    source: course?.source)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }
            Section {
                if shots.isEmpty {
                    Text("There's no shot data for this hole.").foregroundStyle(.secondary)
                }
                ForEach(Array(shots.enumerated()), id: \.offset) { index, shot in
                    let number = shot.shotNumber ?? index + 1
                    let snapshot = ShotSnapshot(holeShot: shot, number: number, hole: hole.holeNumber)
                    if snapshot.path != nil, !BagMetrics.isPutter(shot.club ?? "") {
                        NavigationLink {
                            ShotDetailView(snapshot: snapshot,
                                           prompt: .holeShot(hole: hole, index: index, playedOn: playedOn))
                        } label: {
                            HoleShotRow(number: number, shot: shot)
                        }
                        .accessibilityIdentifier("hole-shot-\(number)")
                    } else {
                        HoleShotRow(number: number, shot: shot)
                    }
                }
            } header: {
                Text("Shots")
            } footer: {
                if !shots.isEmpty {
                    Text("Distances in yards; the last column is how far from the pin each shot finished.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle("Hole \(hole.holeNumber ?? 0)")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var resultLabel: String? {
        switch RoundMetrics.result(score: hole.grossScore, par: hole.par) {
        case .eagleOrBetter: return "Eagle or better"
        case .birdie: return "Birdie"
        case .par: return "Par"
        case .bogey: return "Bogey"
        case .doubleOrWorse: return "Double or worse"
        case .none: return nil
        }
    }
}

struct HoleShotRow: View {
    let number: Int
    let shot: Scorecard.HoleShot

    private var distance: Double? { shot.measurement?.total ?? shot.total ?? shot.measurement?.carry }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.footnote.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Theme.pine))
            VStack(alignment: .leading, spacing: 2) {
                Text(shot.club.map(ClubMetrics.label) ?? "Shot").foregroundStyle(Theme.ink)
                Text(lies).font(.footnote).foregroundStyle(.secondary)
                if let detail { Text(detail).font(.caption).foregroundStyle(.tertiary) }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(distance.map { "\(Int(Units.yards(fromMeters: $0).rounded())) yd" } ?? "–")
                    .font(Theme.score(.title3)).foregroundStyle(Theme.ink)
                if let pin = shot.measurement?.distanceFromPin {
                    Text(Self.pinDistance(meters: pin)).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var lies: String {
        let from = shot.launchLie.map(Metrics.kindLabel)
        let to = shot.finalLie.map(Metrics.kindLabel)
        switch (from, to) {
        case let (f?, t?): return "\(f) to \(t)"
        case let (f?, nil): return "From \(f.lowercased())"
        case let (nil, t?): return "To \(t.lowercased())"
        default: return shot.shotResult.map(Metrics.kindLabel) ?? ""
        }
    }

    private var detail: String? {
        guard let m = shot.measurement else { return nil }
        var parts: [String] = []
        if let speed = m.ballSpeed { parts.append("\(Int((speed * Units.mphPerMetersPerSecond).rounded())) mph ball") }
        if let carry = m.carry, carry > 0 { parts.append("\(Int(Units.yards(fromMeters: carry).rounded())) yd carry") }
        if let side = m.carrySide, abs(side) >= 0.5 {
            parts.append("\(Int(Units.yards(fromMeters: abs(side)).rounded())) yd \(side > 0 ? "right" : "left")")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Feet once the ball is close, yards otherwise.
    static func pinDistance(meters: Double) -> String {
        let yards = Units.yards(fromMeters: meters)
        if yards < 20 { return "\(Int((yards * 3).rounded())) ft from pin" }
        return "\(Int(yards.rounded())) yd from pin"
    }
}
