import SwiftData
import SwiftUI
import TrackManKit

/// Where the Practice tab keeps the routine picked for the next range
/// session.
enum NextRoutine {
    static let storageKey = "practice.nextRoutineID"

    /// The picked routine, else the one graded last, else the newest.
    static func resolve(pickedID: String, routines: [StoredRoutine], runs: [StoredRoutineRun]) -> StoredRoutine? {
        if let picked = routines.first(where: { $0.id.uuidString == pickedID }) { return picked }
        if let lastRun = runs.max(by: { $0.sessionDate < $1.sessionDate }),
           let graded = routines.first(where: { $0.id == lastRun.routineID }) {
            return graded
        }
        return routines.last
    }
}

/// The top of the Practice tab: the routine for your next range session,
/// with Start (its drills, and grading a session) and Switch.
struct NextSessionCard: View {
    let routine: StoredRoutine?
    let lastRun: StoredRoutineRun?
    let onStart: () -> Void
    let onSwitch: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(routine == nil ? "Plan your next range session" : "Next range session")
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(.white.opacity(0.75))
            if let routine {
                let drills = routine.drills.count
                Text("\(routine.name) · \(drills) \(drills == 1 ? "drill" : "drills")")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.85))
            } else {
                Text("Practice with targets")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                Text("Pick a routine of drills, like carry 150 ±5 yd with a 7 iron. Hit it on the range and the app scores every shot.")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.85))
            }
            HStack(spacing: 10) {
                if routine != nil {
                    Button(action: onStart) {
                        Text("Start")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Theme.pine)
                            .padding(.horizontal, 16).padding(.vertical, 8)
                            .background(.white, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Button(action: onSwitch) {
                    Text(routine == nil ? "Choose a routine" : "Switch routine")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(routine == nil ? Theme.pine : .white)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background {
                            if routine == nil {
                                Capsule().fill(.white)
                            } else {
                                Capsule().strokeBorder(.white.opacity(0.5))
                            }
                        }
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Theme.roundHeader, in: RoundedRectangle(cornerRadius: 16))
    }

    private var detail: String {
        let howTo = "Hit it on TrackMan, then grade the session here."
        guard let lastRun, let score = Format.percent(lastRun.score) else {
            return "Not graded yet. \(howTo)"
        }
        return "Last score \(score) on \(lastRun.sessionDate.formatted(.dateTime.month().day())). \(howTo)"
    }
}

/// Median carry for every club, longest first, as a strip of chips. Tapping
/// it opens the full yardages page.
struct YardagesCard: View {
    @Query(sort: \StoredShot.date) private var allShots: [StoredShot]
    /// The app-wide time frame, as on the yardages page.
    @AppStorage(RoundWindow.storageKey) private var window: RoundWindow = .all

    private var report: BagReport {
        BagMetrics.report(allShots.filter { window.contains($0.date) }.map(\.record))
    }

    private var subtitle: String {
        switch window {
        case .last5, .all: return "Median carry from all your practice"
        case .month: return "Median carry, last month"
        case .threeMonths: return "Median carry, last 3 months"
        case .sixMonths: return "Median carry, last 6 months"
        case .year: return "Median carry, last year"
        }
    }

    var body: some View {
        let clubs = report.clubs
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("My yardages").font(.headline).foregroundStyle(Theme.ink)
                    Text(clubs.isEmpty ? "How far each club carries" : subtitle)
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Text("See all").font(.subheadline).foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
            }
            if clubs.isEmpty {
                Text("Hit at least \(BagMetrics.minimumShots) shots with a club on TrackMan and its carry shows up here.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(clubs) { club in
                            VStack(spacing: 1) {
                                Text("\(Int(club.medianCarry.rounded()))")
                                    .font(Theme.score(.headline))
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.ink)
                                Text(club.label)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .frame(minWidth: 48)
                            .padding(.vertical, 6).padding(.horizontal, 4)
                            .background(Theme.ground, in: RoundedRectangle(cornerRadius: 10))
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("\(club.label), \(Int(club.medianCarry.rounded())) yards")
                        }
                    }
                }
            }
        }
        .padding()
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: Theme.ink.opacity(0.06), radius: 1, y: 1)
        .contentShape(RoundedRectangle(cornerRadius: 16))
    }
}
