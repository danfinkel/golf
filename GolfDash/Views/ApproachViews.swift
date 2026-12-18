import SwiftUI
import TrackManKit

/// Progress card: average feet left to the pin after approach shots from 50
/// to 200 yards, in 25 yard bands. Outside "All", each band also says how
/// the time frame compares with every round.
struct ApproachProximityCard: View {
    let report: ApproachProximityReport
    /// Every round, to compare the time frame against; nil when the time
    /// frame already is every round.
    let overall: ApproachProximityReport?
    let window: RoundWindow

    /// The longest bar, feet, so bars share one scale.
    private var scaleFeet: Double {
        max(report.buckets.compactMap(\.averageFeet).max() ?? 0, 1)
    }

    private var subtitle: String {
        guard report.shots > 0 else { return "Feet left from 50–200 yd \(window.phrase)" }
        return "Average feet left · \(report.shots) \(report.shots == 1 ? "approach" : "approaches") \(window.phrase)"
    }

    var body: some View {
        DashboardCard(title: "Approach proximity", subtitle: subtitle,
                      headline: report.averageFeet.map { "\(Int($0.rounded())) ft" }, showsChevron: false) {
            if report.shots == 0 {
                EmptyChartText("Needs approach shots from 50–200 yards that TrackMan followed to the green.")
            } else {
                VStack(spacing: 10) {
                    ForEach(report.buckets) { bucket in
                        row(bucket)
                    }
                    if overall != nil {
                        Text("Arrows compare with all your rounds.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    /// One band: its yards, a bar for the feet left, the number and how many
    /// shots it rests on. All in one row so labels always sit on their bar.
    private func row(_ bucket: ApproachBucket) -> some View {
        HStack(spacing: 10) {
            Text(bucket.label)
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.ink)
                .frame(width: 58, alignment: .leading)
            GeometryReader { proxy in
                Capsule()
                    .fill(Theme.fairway)
                    .frame(width: max(proxy.size.width * (bucket.averageFeet ?? 0) / scaleFeet, bucket.averageFeet == nil ? 0 : 4))
                    .frame(maxHeight: .infinity)
            }
            .frame(height: 10)
            Text(bucket.averageFeet.map { "\(Int($0.rounded())) ft" } ?? "–")
                .font(Theme.score(.subheadline))
                .foregroundStyle(bucket.averageFeet == nil ? Color.secondary : Theme.pine)
                .frame(width: 46, alignment: .trailing)
            change(bucket)
                .frame(width: 40, alignment: .trailing)
            Text(bucket.shots > 0 ? "\(bucket.shots)×" : "")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 26, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText(bucket))
    }

    /// Feet closer (green, down arrow) or further (red, up arrow) than over
    /// every round; nothing under a foot or without both numbers.
    @ViewBuilder
    private func change(_ bucket: ApproachBucket) -> some View {
        if let delta = delta(bucket), abs(delta) >= 1 {
            Label("\(Int(abs(delta).rounded()))", systemImage: delta < 0 ? "arrow.down" : "arrow.up")
                .labelStyle(.titleAndIcon)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(delta < 0 ? Theme.fairway : Theme.flag)
        } else {
            Text("")
        }
    }

    private func delta(_ bucket: ApproachBucket) -> Double? {
        guard let now = bucket.averageFeet, let then = overall?.bucket(from: bucket.fromYards)?.averageFeet else { return nil }
        return now - then
    }

    private func accessibilityText(_ bucket: ApproachBucket) -> String {
        guard let feet = bucket.averageFeet else { return "\(bucket.label) yards: no shots" }
        var text = "\(bucket.label) yards: \(Int(feet.rounded())) feet left on average over \(bucket.shots) shots"
        if let delta = delta(bucket), abs(delta) >= 1 {
            text += ", \(Int(abs(delta).rounded())) feet \(delta < 0 ? "closer" : "further") than across all rounds"
        }
        return text
    }
}
