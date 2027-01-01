import Charts
import SwiftData
import SwiftUI
import TrackManKit

/// Pick sessions, then a club and a topic, then read the report.
struct DeepDiveFlow: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<String>

    /// Opens with these sessions already ticked (for example, one day's).
    init(preselected: Set<String> = []) {
        _selected = State(initialValue: preselected)
    }

    var body: some View {
        NavigationStack {
            SessionPickerView(selected: $selected)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                    }
                }
        }
    }
}

struct SessionPickerView: View {
    @Binding var selected: Set<String>
    @Query(filter: #Predicate<StoredActivity> { $0.roundID == nil }, sort: \StoredActivity.date, order: .reverse) private var activities: [StoredActivity]

    /// Practice sessions with downloaded shots.
    private var sessions: [StoredActivity] {
        activities.filter { $0.shotsFetched && ($0.strokeCount ?? 0) > 0 && Metrics.isFullSwing(typename: $0.typename, kind: $0.kind) }
    }

    var body: some View {
        List {
            Section {
                HStack {
                    quickPick("Last 5") { Set(sessions.prefix(5).map(\.id)) }
                    quickPick("1M") {
                        let start = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
                        return Set(sessions.filter { $0.date >= start }.map(\.id))
                    }
                    quickPick("All") { Set(sessions.map(\.id)) }
                    Spacer()
                    if !selected.isEmpty {
                        Button("Clear") { selected = [] }.buttonStyle(.borderless)
                    }
                }
            } footer: {
                Text("Choose the sessions to study. More sessions make the findings steadier.")
            }
            Section("Practice sessions") {
                if sessions.isEmpty {
                    Text("No practice sessions with shots yet. Sync or import one first.")
                        .foregroundStyle(.secondary)
                }
                ForEach(sessions) { session in
                    Button {
                        if selected.contains(session.id) { selected.remove(session.id) } else { selected.insert(session.id) }
                    } label: {
                        HStack {
                            Image(systemName: selected.contains(session.id) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selected.contains(session.id) ? Theme.pine : Color.secondary)
                                .font(.title3)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(session.date, format: .dateTime.weekday().month().day().hour().minute())
                                    .foregroundStyle(Theme.ink)
                                Text(session.label)
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(session.strokeCount ?? 0) shots").monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .refreshesFromTrackMan()
        .navigationTitle("Analyze")
        .safeAreaInset(edge: .bottom) {
            NavigationLink {
                TopicPickerView(sessionIDs: selected)
            } label: {
                Text(selected.isEmpty ? "Select sessions" : "Next: \(selected.count) \(selected.count == 1 ? "session" : "sessions")")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(selected.isEmpty)
            .padding()
            .background(.bar)
        }
    }

    private func quickPick(_ title: String, _ pick: @escaping () -> Set<String>) -> some View {
        Button(title) { selected = pick() }
            .buttonStyle(.bordered)
            .controlSize(.small)
    }
}

struct TopicPickerView: View {
    let sessionIDs: Set<String>
    @Query private var shots: [StoredShot]
    @State private var club: String?
    @State private var question = ""
    /// The shots as plain values, converted once rather than on every redraw.
    @State private var records: [ShotRecord] = []
    @State private var pickedDefaultClub = false

    init(sessionIDs: Set<String>) {
        self.sessionIDs = sessionIDs
        let ids = Array(sessionIDs)
        _shots = Query(filter: #Predicate<StoredShot> { ids.contains($0.activityID) }, sort: \StoredShot.date)
    }

    private struct ClubCount: Identifiable {
        let club: String
        let count: Int
        var id: String { club }
    }

    private var clubs: [ClubCount] {
        Dictionary(grouping: records, by: \.club).map { ClubCount(club: $0.key, count: $0.value.count) }.sorted { $0.count > $1.count }
    }

    var body: some View {
        List {
            Section("Club") {
                Picker("Club", selection: $club) {
                    Text("All clubs (\(records.count))").tag(String?.none)
                    ForEach(clubs) { entry in
                        Text("\(ClubMetrics.label(entry.club)) (\(entry.count))").tag(Optional(entry.club))
                    }
                }
                .pickerStyle(.navigationLink)
            }
            Section("What to study") {
                ForEach(DeepDiveTopic.allCases) { topic in
                    NavigationLink {
                        // The report is worked out when the page opens, not
                        // for every topic each time this list redraws.
                        DeepDiveReportLoader(topic: topic, shots: records, club: club)
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: topic.symbol)
                                .font(.title3)
                                .foregroundStyle(Theme.pine)
                                .frame(width: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(topic.title).font(.headline).foregroundStyle(Theme.ink)
                                Text(topic.blurb).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            Section {
                TextField("For example: why do my 7 irons go short?", text: $question, axis: .vertical)
                    .lineLimit(2...4)
                    .disabled(!OnDeviceAI.isAvailable)
                NavigationLink {
                    QuestionAnswerView(question: question.trimmingCharacters(in: .whitespacesAndNewlines),
                                       shots: records, club: club)
                } label: {
                    Label("Ask", systemImage: "sparkles")
                }
                .disabled(!OnDeviceAI.isAvailable || question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } header: {
                Text("Ask the coach")
            } footer: {
                switch OnDeviceAI.status {
                case .available:
                    Text("Apple Intelligence picks the analyses and explains them, on your iPhone. The numbers and charts are computed from your shots.")
                case .unavailable(let reason):
                    Text(reason)
                }
            }
        }
        .navigationTitle("Choose a study")
        .task(id: shots.count) {
            records = shots.map(\.record)
            // Start on Driver once. Coming back from the club list fires
            // this view's appear again, which used to undo "All clubs".
            if !pickedDefaultClub, !records.isEmpty {
                pickedDefaultClub = true
                if club == nil, records.contains(where: { DriverMetrics.isDriver($0.club) }) { club = "Driver" }
            }
        }
    }
}

/// Works out a report off the main thread, then shows it. With every club
/// and every session that can be thousands of shots.
struct DeepDiveReportLoader: View {
    let topic: DeepDiveTopic
    let shots: [ShotRecord]
    let club: String?
    @State private var report: DeepDiveReport?

    var body: some View {
        Group {
            if let report {
                DeepDiveReportView(report: report, shots: shots)
            } else {
                ProgressView("Crunching \(shots.count) shots…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.ground.ignoresSafeArea())
                    .navigationTitle(topic.title)
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
        .task {
            guard report == nil else { return }
            let topic = topic, shots = shots, club = club
            report = await Task.detached(priority: .userInitiated) {
                DeepDive.run(topic, shots: shots, club: club)
            }.value
        }
    }
}

struct DeepDiveReportView: View {
    let report: DeepDiveReport
    /// The shots behind the report, for the coach's follow-up questions.
    let shots: [ShotRecord]
    @State private var chat: CoachChat

    init(report: DeepDiveReport, shots: [ShotRecord]) {
        self.report = report
        self.shots = shots
        _chat = State(initialValue: CoachChat(opening: .writeup(report), shots: shots, club: report.club))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Text("\(report.club.map(ClubMetrics.label) ?? "All clubs") · \(report.shotCount) shots · \(report.sessionCount) \(report.sessionCount == 1 ? "session" : "sessions")")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !report.keyStats.isEmpty {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        ForEach(report.keyStats) { stat in
                            StatTile(label: stat.label, value: stat.value, detail: stat.detail)
                        }
                    }
                }
                if !report.keyStats.isEmpty, OnDeviceAI.isAvailable {
                    WriteupCard(chat: chat)
                    CoachFollowUps(chat: chat)
                }
                if !report.findings.isEmpty {
                    DashboardCard(title: "What the numbers say", subtitle: "Computed from your shots", headline: nil, showsChevron: false) {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(report.findings, id: \.self) { finding in
                                HStack(alignment: .top, spacing: 10) {
                                    Circle().fill(Theme.flag).frame(width: 8, height: 8).padding(.top, 6)
                                    Text(finding).foregroundStyle(Theme.ink)
                                }
                            }
                        }
                    }
                }
                ForEach(report.charts) { chart in
                    DashboardCard(title: chart.title, subtitle: subtitle(chart), headline: nil, showsChevron: false) {
                        DeepDiveChartView(chart: chart, club: report.club)
                    }
                }
                if !report.missing.isEmpty {
                    Text("Not measured in these sessions: \(report.missing.map(\.label).joined(separator: ", ")). TrackMan only records some numbers with certain setups.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if report.keyStats.isEmpty {
                    Text("Nothing to analyze: these shots have none of the numbers this study needs.")
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle(report.topic.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func subtitle(_ chart: DeepDiveChart) -> String {
        switch chart {
        case .histogram(_, let metric, _): return "How often each \(metric.label.lowercased()) occurs"
        case .trend: return "Average per session"
        case .scatter(_, let r):
            return r.correlation.map { "Each dot is a shot · r = \($0.formatted(.number.precision(.fractionLength(2))))" } ?? "Each dot is a shot"
        case .buckets: return "Share of shots"
        case .strikeMap: return "Impact on the face, as you look at it"
        }
    }
}

struct DeepDiveChartView: View {
    let chart: DeepDiveChart
    /// The club studied, if one. The strike map is drawn on its face.
    var club: String? = nil

    var body: some View {
        switch chart {
        case .histogram(_, let metric, let bins):
            Chart(bins) { bin in
                // Numeric x needs explicit start and end, or the bars have no width.
                BarMark(
                    xStart: .value(metric.label, bin.lower + (bin.upper - bin.lower) * 0.04),
                    xEnd: .value(metric.label, bin.upper - (bin.upper - bin.lower) * 0.04),
                    y: .value("Shots", bin.count)
                )
                .foregroundStyle(Theme.fairway)
            }
            .chartXAxisLabel(metric.unit)
            .frame(height: 160)

        case .trend(_, let metric, let points):
            Chart(points) { point in
                LineMark(x: .value("Session", point.date), y: .value(metric.label, point.mean))
                    .foregroundStyle(Theme.pine)
                PointMark(x: .value("Session", point.date), y: .value(metric.label, point.mean))
                    .foregroundStyle(point.id == points.last?.id ? Theme.flag : Theme.pine)
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartYAxisLabel(metric.unit)
            .frame(height: 160)

        case .scatter(_, let r):
            let xs = r.points.map(\.x)
            Chart {
                ForEach(Array(Self.thinned(r.points).enumerated()), id: \.offset) { _, p in
                    PointMark(x: .value(r.x.label, p.x), y: .value(r.y.label, p.y))
                        .foregroundStyle(Theme.fairway.opacity(0.8))
                        .symbolSize(24)
                }
                if let slope = r.slope, let intercept = r.intercept, let lo = xs.min(), let hi = xs.max() {
                    LineMark(x: .value(r.x.label, lo), y: .value(r.y.label, intercept + slope * lo), series: .value("Fit", "fit"))
                        .foregroundStyle(Theme.pine)
                    LineMark(x: .value(r.x.label, hi), y: .value(r.y.label, intercept + slope * hi), series: .value("Fit", "fit"))
                        .foregroundStyle(Theme.pine)
                }
            }
            .chartXAxisLabel("\(r.x.label) (\(r.x.unit))")
            .chartYAxisLabel("\(r.y.label) (\(r.y.unit))")
            .chartYScale(domain: .automatic(includesZero: false))
            .frame(height: 220)

        case .buckets(_, let buckets):
            VStack(spacing: 8) {
                ForEach(buckets) { bucket in
                    HStack {
                        Text(bucket.label).font(.subheadline).frame(width: 80, alignment: .leading)
                        GeometryReader { geo in
                            Capsule().fill(Theme.pine.opacity(0.15))
                                .overlay(alignment: .leading) {
                                    Capsule().fill(Theme.pine).frame(width: max(4, geo.size.width * bucket.share))
                                }
                        }
                        .frame(height: 12)
                        Text("\(Int((bucket.share * 100).rounded()))%")
                            .font(.subheadline.weight(.semibold)).monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                    }
                }
            }

        case .strikeMap(_, let points) where club != nil:
            ClubFaceView(kind: ClubFaceKind(club: club),
                         strikes: points.map { FaceStrike(toe: $0.x, high: $0.y) })
                .frame(height: 200)

        case .strikeMap(_, let points):
            Chart {
                RuleMark(x: .value("Center", 0)).foregroundStyle(Theme.ink.opacity(0.2))
                RuleMark(y: .value("Center", 0)).foregroundStyle(Theme.ink.opacity(0.2))
                ForEach(Array(Self.thinned(points).enumerated()), id: \.offset) { _, p in
                    PointMark(x: .value("Toe/heel", p.x), y: .value("High/low", p.y))
                        .foregroundStyle(abs(p.x) <= 10 && abs(p.y) <= 10 ? Theme.pine : Theme.flag)
                        .symbolSize(30)
                }
            }
            .chartXScale(domain: -35...35)
            .chartYScale(domain: -25...25)
            .chartXAxisLabel("heel · mm · toe")
            .frame(height: 200)
        }
    }
}

extension DeepDiveChartView {
    /// Dots drawn at most. Thousands of marks (every club over every
    /// session) make Swift Charts slow and heavy for no visible gain; an
    /// even spread of the shots keeps the picture the same.
    static let maxDots = 600

    static func thinned(_ points: [ScatterPoint]) -> [ScatterPoint] {
        let finite = points.filter { $0.x.isFinite && $0.y.isFinite }
        guard finite.count > maxDots else { return finite }
        let step = Double(finite.count) / Double(maxDots)
        return (0..<maxDots).map { finite[Int(Double($0) * step)] }
    }
}

/// Apple Intelligence's take on a preset report, written from its facts.
struct WriteupCard: View {
    let chat: CoachChat

    var body: some View {
        DashboardCard(title: "Coach's read", subtitle: "Written on your iPhone by Apple Intelligence", headline: nil, showsChevron: false) {
            if let writeup = chat.writeup {
                AIText(headline: writeup.headline, text: writeup.summary, tips: writeup.tips)
            } else if let error = chat.openingError {
                Text(error).font(.subheadline).foregroundStyle(.secondary)
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Reading your numbers…").font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .task { await chat.start() }
    }
}

/// Headline, paragraph and tips from the model.
struct AIText: View {
    let headline: String
    let text: String
    let tips: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(headline).font(.headline).foregroundStyle(Theme.ink)
            Text(text).foregroundStyle(Theme.ink)
            if !tips.isEmpty {
                Text("Practice").font(.caption.weight(.semibold)).textCase(.uppercase).tracking(0.6).foregroundStyle(.secondary)
                ForEach(Array(tips.enumerated()), id: \.offset) { _, tip in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "figure.golf").foregroundStyle(Theme.pine).font(.footnote).padding(.top, 2)
                        Text(tip).foregroundStyle(Theme.ink)
                    }
                }
            }
        }
    }
}

/// The coach's answers so far, then a box to ask the next question. The
/// model keeps the conversation, so "why?" or "what drill?" works.
struct CoachFollowUps: View {
    let chat: CoachChat
    /// Hides the first turn, for a page that shows it as its main answer.
    var skipFirst = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    private var shownTurns: ArraySlice<CoachChat.Turn> { skipFirst ? chat.turns.dropFirst() : chat.turns[...] }

    var body: some View {
        if chat.isReady {
            ForEach(shownTurns) { turn in
                CoachTurnView(turn: turn)
            }
            DashboardCard(title: chat.turns.count > (skipFirst ? 1 : 0) ? "Ask another" : "Ask the coach",
                          subtitle: "Follow up on this read", headline: nil, showsChevron: false) {
                if draft.isEmpty, !chat.isResponding {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(chat.suggestions, id: \.self) { suggestion in
                                Button(suggestion) { send(suggestion) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                            }
                        }
                    }
                }
                HStack(alignment: .bottom, spacing: 8) {
                    TextField("Ask a follow-up", text: $draft, axis: .vertical)
                        .lineLimit(1...4)
                        .focused($focused)
                        .submitLabel(.send)
                        .onSubmit { send(draft) }
                        .padding(10)
                        .background(Theme.ground, in: RoundedRectangle(cornerRadius: 10))
                    Button {
                        send(draft)
                    } label: {
                        Image(systemName: "arrow.up.circle.fill").font(.title)
                    }
                    .disabled(chat.isResponding || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("Send")
                }
            }
        }
    }

    private func send(_ text: String) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !chat.isResponding else { return }
        draft = ""
        focused = false
        Task { await chat.ask(question) }
    }
}

/// One follow-up: the question, then the answer with its charts.
struct CoachTurnView: View {
    let turn: CoachChat.Turn

    var body: some View {
        VStack(alignment: .trailing, spacing: 10) {
            Text(turn.question)
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.pine, in: RoundedRectangle(cornerRadius: 16))
                .frame(maxWidth: 300, alignment: .trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
            if let answer = turn.answer {
                DashboardCard(title: "Coach", subtitle: "Apple Intelligence, from your numbers", headline: nil, showsChevron: false) {
                    AIText(headline: answer.headline, text: answer.explanation, tips: answer.tips)
                }
                ForEach(answer.charts) { chart in
                    DashboardCard(title: chart.title, subtitle: "Computed from your shots", headline: nil, showsChevron: false) {
                        DeepDiveChartView(chart: chart)
                    }
                }
            } else if let error = turn.error {
                DashboardCard(title: "Couldn't answer", subtitle: error, headline: nil, showsChevron: false) { EmptyView() }
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Looking through your shots…").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// A typed question: the model calls the analysis tools, answers, and asks
/// for charts that the app computes. Follow-ups continue the conversation.
struct QuestionAnswerView: View {
    let question: String
    let shots: [ShotRecord]
    let club: String?
    @State private var chat: CoachChat

    init(question: String, shots: [ShotRecord], club: String?) {
        self.question = question
        self.shots = shots
        self.club = club
        _chat = State(initialValue: CoachChat(opening: .question(question), shots: shots, club: club))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Text("\u{201C}\(question)\u{201D}")
                    .font(Theme.display(.title3))
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("\(club.map(ClubMetrics.label) ?? "All clubs") · \(shots.count) shots")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let first = chat.turns.first {
                    if let answer = first.answer {
                        DashboardCard(title: "Answer", subtitle: "Apple Intelligence, from your numbers", headline: nil, showsChevron: false) {
                            AIText(headline: answer.headline, text: answer.explanation, tips: answer.tips)
                        }
                        ForEach(answer.charts) { chart in
                            DashboardCard(title: chart.title, subtitle: "Computed from your shots", headline: nil, showsChevron: false) {
                                DeepDiveChartView(chart: chart, club: club)
                            }
                        }
                        Text("The model chose what to look at; every number it quotes came from the analysis tools. Check anything surprising against the preset studies.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else if let error = first.error {
                        DashboardCard(title: "Couldn't answer", subtitle: error, headline: nil, showsChevron: false) { EmptyView() }
                    }
                }
                if chat.turns.first?.answer == nil, chat.turns.first?.error == nil {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Looking through your shots…").foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 20)
                }
                CoachFollowUps(chat: chat, skipFirst: true)
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle("Ask the coach")
        .navigationBarTitleDisplayMode(.inline)
        .task { await chat.start() }
    }
}
