import SwiftUI
import TrackManKit

extension RoundWindow {
    /// Where the app keeps its one time frame. Every page that filters by
    /// time reads and writes it, so a choice made on one page holds on all.
    static let storageKey = "timeFrame"

    /// The time frames without "Last 5", for pages that filter practice
    /// shots or dates rather than rounds.
    static let datedCases: [RoundWindow] = allCases.filter { $0 != .last5 }

    /// Whether a date falls inside the window. "Last 5" counts as all time
    /// here; pages that pick rounds use `select` instead.
    func contains(_ date: Date, now: Date = Date()) -> Bool {
        guard let start = start(now: now) else { return true }
        return date >= start
    }
}

/// The one time-frame picker: 1M, 3M, 6M, 1Y, All, plus Last 5 on pages
/// that analyze rounds. Bind it to `@AppStorage(RoundWindow.storageKey)`.
struct TimeFramePicker: View {
    @Binding var window: RoundWindow
    /// Off on practice pages, where "last 5" has no meaning: there a stored
    /// Last 5 shows, and filters, as All.
    var includesLast5 = true

    private var options: [RoundWindow] { includesLast5 ? RoundWindow.allCases : RoundWindow.datedCases }

    private var selection: Binding<RoundWindow> {
        Binding {
            includesLast5 || window != .last5 ? window : .all
        } set: {
            window = $0
        }
    }

    var body: some View {
        Picker("Time frame", selection: selection) {
            ForEach(options) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
    }
}
