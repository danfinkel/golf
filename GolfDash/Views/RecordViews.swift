import SwiftData
import SwiftUI
import TrackManKit

extension PersonalRecords {
    /// The golfer's bests over everything on the phone. `shots` are practice
    /// shots; the rounds bring their own.
    init(rounds: [StoredRound], shots: [StoredShot], history: [StoredHandicap]) {
        let finished = rounds.filter(\.isFinished)
        let courseShots = finished.flatMap { round in
            round.holes.flatMap { $0.shots ?? [] }.map {
                Shot(source: .round(id: round.id), date: round.date, club: $0.club,
                     clubSpeed: $0.measurement?.clubSpeed, ballSpeed: $0.measurement?.ballSpeed)
            }
        }
        self.init(
            rounds: finished.map {
                Round(id: $0.id, date: $0.date, holesPlayed: $0.holesPlayed, grossScore: $0.grossScore, birdies: $0.birdies,
                      putts: $0.putts, greens: $0.greensInRegulation, longestDrive: $0.driveMaxMeters,
                      topBallSpeed: $0.topBallSpeedMetersPerSecond)
            },
            shots: courseShots + shots.map {
                Shot(source: .practiceShot(id: $0.id, sessionID: $0.activityID), date: $0.date, club: $0.club,
                     clubSpeed: $0.clubSpeed, ballSpeed: $0.ballSpeed, total: $0.total)
            },
            handicaps: history.map { (date: $0.date, value: $0.value) }
        )
    }
}

extension PersonalRecord {
    var valueLabel: String { label(for: value) }

    var previousLabel: String? { previous.map(label(for:)) }

    private func label(for value: Double) -> String {
        switch kind {
        case .longestDrive, .longestPracticeDrive: return Format.yards(value) ?? "–"
        case .clubSpeed, .ballSpeed: return Format.mph(value) ?? "–"
        case .lowestHandicap: return Format.handicap(value)
        default: return Format.whole(value).map { "\($0)" } ?? "–"
        }
    }

    /// The name under the number on the Progress card.
    fileprivate var shortLabel: String {
        switch kind {
        case .best18: return "Best 18"
        case .best9: return "Best 9"
        case .longestDrive, .longestPracticeDrive: return "Longest drive"
        case .clubSpeed: return "Club speed"
        case .ballSpeed: return "Ball speed"
        case .lowestHandicap: return "Low handicap"
        case .mostBirdies: return "Most birdies"
        default: return kind.label
        }
    }
}

/// Progress's way into personal records: three of them, and how many are
/// new. Has its own queries, so it isn't worked out again each time the
/// time frame changes. Shows nothing until there's a record.
struct PersonalRecordsCard: View {
    @Query private var rounds: [StoredRound]
    @Query private var shots: [StoredShot]
    @Query private var history: [StoredHandicap]

    var body: some View {
        let records = PersonalRecords(rounds: rounds, shots: shots, history: history)
        if !records.all.isEmpty {
            let new = records.all.filter { $0.isNew() }.count
            NavigationLink {
                PersonalRecordsView()
            } label: {
                DashboardCard(title: "Personal records", subtitle: new > 0 ? "All time · \(new) new" : "All time", headline: nil) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(records.highlights) { record in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(record.valueLabel)
                                    .font(Theme.score(.title2)).foregroundStyle(Theme.pine)
                                Text(record.shortLabel)
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }
}

/// Every personal record, all time. Each opens the round or shot that set it.
struct PersonalRecordsView: View {
    @EnvironmentObject private var sync: SyncService
    @Query private var rounds: [StoredRound]
    @Query private var shots: [StoredShot]
    @Query private var history: [StoredHandicap]

    var body: some View {
        let records = PersonalRecords(rounds: rounds, shots: shots, history: history)
        let roundsByID = Dictionary(rounds.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        List {
            if records.all.isEmpty {
                NoDataHint(trackMan: "Play a round or hit some shots with TrackMan, then pull down to refresh.",
                           files: "Import a CSV of your rounds or shots to see your records.")
            }
            section("Scoring", records.scoring, rounds: roundsByID)
            section("Speed and distance", records.power, rounds: roundsByID)
            if !records.all.isEmpty {
                Section {} footer: {
                    Text("All time, from finished rounds and practice. Matching a record keeps the first date. Shots with a speed that can't be right are left out.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.ground.ignoresSafeArea())
        .refreshesFromTrackMan()
        .navigationTitle("Personal records")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func section(_ title: String, _ records: [PersonalRecord], rounds: [String: StoredRound]) -> some View {
        if !records.isEmpty {
            Section(title) {
                ForEach(records) { record in
                    NavigationLink {
                        destination(record, rounds: rounds)
                    } label: {
                        PersonalRecordRow(record: record, courseName: courseName(record, rounds: rounds))
                    }
                    .accessibilityIdentifier("record-\(record.id)")
                }
            }
        }
    }

    private func courseName(_ record: PersonalRecord, rounds: [String: StoredRound]) -> String? {
        guard case .round(let id) = record.source else { return nil }
        return rounds[id]?.courseName
    }

    @ViewBuilder private func destination(_ record: PersonalRecord, rounds: [String: StoredRound]) -> some View {
        switch record.source {
        case .round(let id):
            if let round = rounds[id] { RoundDetailView(round: round) }
        case .practiceShot(let id, let sessionID):
            PracticeShotPage(shotID: id, sessionID: sessionID)
        case .handicap:
            HandicapDetailView(sync: sync)
        }
    }
}

struct PersonalRecordRow: View {
    let record: PersonalRecord
    let courseName: String?

    private var detail: String {
        [record.date.formatted(.dateTime.month().day().year()), courseName ?? record.club.map(ClubMetrics.label)]
            .compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(record.kind.label).foregroundStyle(Theme.ink)
                    if record.isNew() {
                        Text("New")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.pine)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Theme.pine.opacity(0.12), in: Capsule())
                    }
                }
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 0) {
                Text(record.valueLabel).font(Theme.score(.title2)).foregroundStyle(Theme.pine)
                if let previous = record.previousLabel {
                    Text("Was \(previous)").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .fixedSize()
        }
        .accessibilityElement(children: .combine)
    }
}

/// One practice shot opened by id: looks up its session, for its number and
/// the other strikes shown with it.
struct PracticeShotPage: View {
    let shotID: String
    @Query private var shots: [StoredShot]

    init(shotID: String, sessionID: String) {
        self.shotID = shotID
        _shots = Query(filter: #Predicate<StoredShot> { $0.activityID == sessionID }, sort: \StoredShot.date)
    }

    var body: some View {
        let ordered = shots.inHitOrder
        if let index = ordered.firstIndex(where: { $0.id == shotID }) {
            SessionShotPage(shot: ordered[index], number: index + 1, session: shots)
        } else {
            ContentUnavailableView("Shot not found", systemImage: "questionmark.circle",
                                   description: Text("Go back, pull down to refresh, and try again."))
        }
    }
}
