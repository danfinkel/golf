import SwiftData
import SwiftUI
import TrackManKit

/// The Progress tab: am I getting better? Handicap, where strokes go,
/// trends, approach proximity, driving and practice against scoring, all under
/// one time frame, plus all-time personal records.
struct ProgressTab: View {
    @EnvironmentObject private var sync: SyncService
    @EnvironmentObject private var session: AppSession
    @Query(sort: \StoredRound.date) private var allRounds: [StoredRound]
    @Query(sort: \StoredHandicap.date) private var history: [StoredHandicap]
    @Query(filter: #Predicate<StoredShot> { $0.club == "Driver" }) private var drives: [StoredShot]
    /// The app-wide time frame.
    @AppStorage(RoundWindow.storageKey) private var window: RoundWindow = .all
    @AppStorage(StrokesBaselineLevel.storageKey) private var baseline: StrokesBaselineLevel = .tour

    private var finished: [StoredRound] { allRounds.filter(\.isFinished) }
    /// The rounds in the time frame, newest first.
    private var rounds: [StoredRound] { window.select(finished, date: \.date) }

    /// Drive averages in the time frame, oldest first. The rolling average
    /// is worked out over every round first, as on the drive page.
    private var drivePoints: [DrivePoint] {
        Array(window.select(Metrics.driveTrend(finished.map(\.sample)), date: \.date).reversed())
    }

    private var fairways: FairwaySplit {
        DriverMetrics.fairways(rounds.map { (hit: $0.fairwaysHit, left: $0.fairwaysLeft, right: $0.fairwaysRight) })
    }

    private var longestDrive: Double? {
        rounds.compactMap(\.driveMaxMeters).max().map(Units.yards(fromMeters:))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    SyncStatusView(sync: sync)
                    TimeFramePicker(window: $window)

                    NavigationLink {
                        HandicapDetailView(sync: sync)
                    } label: {
                        handicapCard
                    }
                    .buttonStyle(.plain)

                    if finished.isEmpty {
                        DashboardCard(title: "No rounds yet", subtitle: "Rounds show how you're improving",
                                      headline: nil, showsChevron: false) {
                            NoDataHint(trackMan: "Play a round with TrackMan and pull down to refresh.",
                                       files: "Import a CSV of your rounds to see your trends.")
                        }
                    } else {
                        NavigationLink {
                            StrokesDetailView()
                        } label: {
                            StrokesGainedCard(report: StrokesGained.analyze(rounds.map(\.holes), against: baseline, courses: rounds.courseDifficulties(history: history)), showsChevron: true, window: window)
                        }
                        .buttonStyle(.plain)

                        NavigationLink {
                            RoundTrendsView()
                        } label: {
                            DashboardCard(title: "Trends",
                                          subtitle: "Score, fairways, greens and putts \(window.phrase)",
                                          headline: nil) {
                                Label("What's moving your handicap", systemImage: "chart.line.uptrend.xyaxis")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.pine)
                            }
                        }
                        .buttonStyle(.plain)
                    }

                    // Outside the rounds, since practice alone sets records too.
                    PersonalRecordsCard()

                    if !finished.isEmpty {
                        SectionTitle("Approach")
                        ApproachProximityCard(report: ApproachProximity.analyze(rounds.map(\.holes)),
                                              overall: window == .all ? nil : ApproachProximity.analyze(finished.map(\.holes)),
                                              window: window)

                        SectionTitle("Driving")
                        NavigationLink {
                            DriveDetailView(rounds: finished)
                        } label: {
                            DriveCard(points: drivePoints)
                        }
                        .buttonStyle(.plain)
                        HStack(spacing: 12) {
                            StatTile(label: "Longest drive", value: Format.yards(longestDrive) ?? "–", detail: "In a round")
                            StatTile(label: "Fairways hit", value: Format.percent(fairways.hitShare) ?? "–",
                                     detail: fairways.total > 0 ? "\(fairways.hit) of \(fairways.total) tee shots" : "No fairway data")
                        }
                        if fairways.total > 0 {
                            FairwayCard(split: fairways, subtitle: "Course rounds \(window.phrase)")
                        }
                    }

                    SectionTitle("Practice and scoring")
                    NavigationLink {
                        PracticeVsCourseView()
                    } label: {
                        PracticeVsCourseCard(comparison: PracticeVsCourse.drive(practice: drives.map(\.record), course: finished.flatMap(\.holes)))
                    }
                    .buttonStyle(.plain)
                }
                .padding()
            }
            .background(Theme.ground.ignoresSafeArea())
            .refreshesFromTrackMan()
            .navigationTitle("Progress")
            .settingsButton()
            .tabRoot()
        }
    }

    /// The handicap now, and how far it moved in the time frame.
    private var handicapCard: some View {
        let current = sync.handicap ?? history.last?.value
        // Last 5 starts at the first of your last five rounds.
        let start = window == .last5 ? rounds.last?.date : window.start()
        let inWindow = history.filter { entry in start.map { entry.date >= $0 } ?? true }
        var subtitle = session.usesFiles ? "From your files" : "TrackMan handicap"
        if let first = inWindow.first?.value, let last = inWindow.last?.value, inWindow.count >= 2 {
            let change = last - first
            let size = abs(change).formatted(.number.precision(.fractionLength(1)))
            subtitle = change == 0 ? "No change \(window.phrase)"
                : "\(change < 0 ? "Down" : "Up") \(size) \(window.phrase)"
        }
        return DashboardCard(title: "Handicap", subtitle: subtitle, headline: current.map(Format.handicap)) {
            EmptyView()
        }
    }
}
