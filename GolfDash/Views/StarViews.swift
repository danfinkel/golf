import SwiftData
import SwiftUI

/// The star in the corner of a round's or practice session's page.
struct StarButton: View {
    @Environment(\.modelContext) private var context
    @Query private var stars: [StoredStar]
    private let itemID: String

    init(itemID: String) {
        self.itemID = itemID
        _stars = Query(filter: #Predicate<StoredStar> { $0.itemID == itemID })
    }

    var body: some View {
        Button {
            try? StoredStar.toggle(itemID, in: context)
        } label: {
            Image(systemName: stars.isEmpty ? "star" : "star.fill")
        }
        .tint(stars.isEmpty ? Theme.pine : Theme.flag)
        .accessibilityLabel(stars.isEmpty ? "Add star" : "Remove star")
    }
}

/// The small star beside a starred round or session in a list.
struct StarMark: View {
    var body: some View {
        Image(systemName: "star.fill")
            .font(.caption)
            .foregroundStyle(Theme.flag)
            .accessibilityLabel("Starred")
    }
}

/// All or Starred, above the list it filters.
struct StarFilterPicker: View {
    @Binding var starredOnly: Bool

    var body: some View {
        Picker("Show", selection: $starredOnly) {
            Text("All").tag(false)
            Text("Starred").tag(true)
        }
        .pickerStyle(.segmented)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
    }
}

private struct StarSwipe: ViewModifier {
    @Environment(\.modelContext) private var context
    let itemID: String
    let isStarred: Bool

    func body(content: Content) -> some View {
        content.swipeActions(edge: .leading) {
            Button {
                try? StoredStar.toggle(itemID, in: context)
            } label: {
                Label(isStarred ? "Remove star" : "Add star", systemImage: isStarred ? "star.slash" : "star")
            }
            .tint(Theme.flag)
        }
    }
}

extension View {
    /// Swipe a list row right to star it.
    func starSwipe(_ itemID: String, isStarred: Bool) -> some View {
        modifier(StarSwipe(itemID: itemID, isStarred: isStarred))
    }
}
