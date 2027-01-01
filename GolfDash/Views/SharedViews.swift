import SwiftData
import SwiftUI
import TrackManKit

struct SyncStatusView: View {
    @EnvironmentObject private var session: AppSession
    @ObservedObject var sync: SyncService

    var body: some View {
        if session.isDemo {
            SampleDataBanner()
        } else {
            status
        }
    }

    private var status: some View {
        HStack(spacing: 6) {
            if session.usesFiles {
                Image(systemName: "doc")
                if let last = sync.lastSynced {
                    Text("Your files, last import \(last, format: .relative(presentation: .named))")
                } else {
                    Text("Your files. Import more in Settings.")
                }
            } else if sync.isSyncing {
                ProgressView().controlSize(.small)
                Text(sync.progress ?? "Syncing with TrackMan…")
            } else if let error = sync.lastError {
                Image(systemName: "exclamationmark.triangle")
                Text(error)
            } else if let last = sync.lastSynced {
                Text("Updated \(last, format: .relative(presentation: .named))")
            } else {
                Text("Pull to refresh")
            }
            Spacer()
        }
        .font(.footnote)
        .foregroundStyle(sync.lastError == nil ? Color.secondary : Color.orange)
    }
}

/// Pull to refresh from TrackMan on any page, so a page never has to send
/// you to Home to fetch what it's missing.
struct RefreshFromTrackMan: ViewModifier {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var sync: SyncService
    @Environment(\.modelContext) private var context

    func body(content: Content) -> some View {
        content.refreshable { await sync.sync(session: session, context: context) }
    }
}

extension View {
    /// Adds pull to refresh that syncs with TrackMan. Put it on a List or ScrollView.
    func refreshesFromTrackMan() -> some View {
        modifier(RefreshFromTrackMan())
    }
}

/// Shown where there's nothing yet: how to get data in, which depends on
/// where it comes from.
struct NoDataHint: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var router: TabRouter
    /// What to say when syncing with TrackMan.
    let trackMan: String
    /// What to say when the player brings their own files.
    let files: String
    /// Also offers to type a round in, whichever way data comes.
    var offersRound = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(session.usesFiles ? files : trackMan)
                .foregroundStyle(.secondary)
            if session.usesFiles {
                Button {
                    router.importingFiles = true
                } label: {
                    Label("Import files", systemImage: "doc.badge.plus")
                }
                .buttonStyle(.bordered)
            }
            if offersRound {
                Button {
                    router.addingRound = true
                } label: {
                    Label("Add a round by hand", systemImage: "square.and.pencil")
                }
                .buttonStyle(.bordered)
            }
        }
    }
}

/// Shared card chrome: title, subtitle, headline number, then content.
struct DashboardCard<Content: View>: View {
    let title: String
    let subtitle: String
    let headline: String?
    var showsChevron = true
    /// A round or practice mark before the title, for cards that stand for one.
    var kind: ActivityKind? = nil
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Group {
                        if let kind {
                            Text("\(kind.glyph) \(title)")
                        } else {
                            Text(title)
                        }
                    }
                    .font(.headline).foregroundStyle(Theme.ink)
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                if let headline {
                    Text(headline).font(Theme.score(.title)).foregroundStyle(Theme.pine)
                }
                if showsChevron {
                    Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
                }
            }
            content
        }
        .padding()
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: Theme.ink.opacity(0.06), radius: 1, y: 1)
        .contentShape(RoundedRectangle(cornerRadius: 16))
    }
}

enum Format {
    static func yards(_ value: Double?) -> String? {
        whole(value).map { "\($0) yd" }
    }

    static func mph(_ value: Double?) -> String? {
        whole(value).map { "\($0) mph" }
    }

    static func handicap(_ value: Double) -> String {
        guard let whole = whole(value), Double(whole) == value else {
            return value.formatted(.number.precision(.fractionLength(1)))
        }
        return "\(whole)"
    }

    /// Rounded to a whole number, or nil when it isn't a finite number.
    /// `Int(_:)` traps on NaN and infinity, which took the app down.
    static func whole(_ value: Double?) -> Int? {
        guard let value, value.isFinite, abs(value) < 1e15 else { return nil }
        return Int(value.rounded())
    }

    static func degrees(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(1))))°"
    }

    static func percent(_ share: Double?) -> String? {
        share.map { "\(Int(($0 * 100).rounded()))%" }
    }
}

/// Tiles in two equal columns, every row as tall as its tallest tile.
///
/// Use this instead of a `LazyVGrid` inside a `List`: a lazy grid in a list
/// row can send the list into a recursive layout loop, which iOS ends with a
/// crash, typically when a push or pop resizes the list.
struct TileGrid: Layout {
    var spacing: CGFloat = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 340
        let heights = rowHeights(width: width, subviews: subviews)
        let total = heights.reduce(0, +) + spacing * CGFloat(max(heights.count - 1, 0))
        return CGSize(width: width, height: total)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let column = columnWidth(bounds.width)
        let heights = rowHeights(width: bounds.width, subviews: subviews)
        var y = bounds.minY
        for (row, height) in heights.enumerated() {
            for slot in 0..<2 {
                let index = row * 2 + slot
                guard index < subviews.count else { break }
                let x = bounds.minX + CGFloat(slot) * (column + spacing)
                subviews[index].place(at: CGPoint(x: x, y: y), anchor: .topLeading,
                                      proposal: ProposedViewSize(width: column, height: height))
            }
            y += height + spacing
        }
    }

    private func columnWidth(_ width: CGFloat) -> CGFloat {
        max((width - spacing) / 2, 0)
    }

    private func rowHeights(width: CGFloat, subviews: Subviews) -> [CGFloat] {
        let column = columnWidth(width)
        return stride(from: 0, to: subviews.count, by: 2).map { start in
            subviews[start..<min(start + 2, subviews.count)]
                .map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height }
                .max() ?? 0
        }
    }
}

/// A small labeled number, used in rows of two. `linked` adds the chevron
/// that every tappable tile and card shows.
struct StatTile: View {
    let label: String
    let value: String
    var detail: String? = nil
    /// Shows a chevron when the tile opens a detail page.
    var linked = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                    .font(.caption.weight(.semibold))
                    .textCase(.uppercase)
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                if linked {
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                }
            }
            Text(value)
                .font(Theme.score(.title))
                .foregroundStyle(Theme.pine)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let detail {
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: Theme.ink.opacity(0.06), radius: 1, y: 1)
    }
}

/// Section heading inside a scroll view.
struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(Theme.display(.title2))
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
    }
}

/// Rounds and practice sessions, told apart by the same flag and target
/// marks wherever they're listed: Home, Rounds, Practice and the Feed.
enum ActivityKind {
    case round, practice

    var symbol: String {
        switch self {
        case .round: return "flag.fill"
        case .practice: return "target"
        }
    }

    var tint: Color {
        switch self {
        case .round: return Theme.pine
        case .practice: return Theme.range
        }
    }

    var label: String {
        switch self {
        case .round: return "Round"
        case .practice: return "Practice"
        }
    }
}

extension ActivityKind {
    /// The mark as a small tinted glyph inside a line of text, so a row
    /// keeps its full width: `Text("\(ActivityKind.round.glyph) Pine Hills")`.
    var glyph: Text {
        Text(Image(systemName: symbol))
            .font(.caption)
            .foregroundStyle(tint)
    }
}
