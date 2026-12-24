import SwiftData
import SwiftUI
import TrackManKit

/// On a simulator session's page: what kind of practice it was, and for
/// target practice, the way in to misses by distance.
struct SimulatorThemeSection: View {
    let session: StoredActivity
    @Environment(\.modelContext) private var context

    private var theme: Binding<SimulatorTheme> {
        Binding {
            session.simulatorTheme ?? .other
        } set: { picked in
            session.theme = picked.rawValue
            StoredTargetPractice.record(for: session.id, in: context).theme = picked.rawValue
            try? context.save()
        }
    }

    var body: some View {
        Section {
            Picker("Session type", selection: theme) {
                ForEach(SimulatorTheme.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            if session.simulatorTheme == .targetPractice {
                NavigationLink {
                    TargetPracticeView(activityID: session.id)
                } label: {
                    Label("Misses by distance", systemImage: "scope")
                }
            }
        } footer: {
            Text("TrackMan only says this was on the simulator. Change the type if it wasn't target practice.")
        }
    }
}

/// Target practice broken down by pin distance. TrackMan doesn't save the
/// distances, so the golfer enters one per block of shots; the results
/// below follow as they type.
struct TargetPracticeView: View {
    let activityID: String
    @Environment(\.modelContext) private var context
    @Query private var shots: [StoredShot]
    @Query private var records: [StoredTargetPractice]
    @FocusState private var focused: String?

    init(activityID: String) {
        self.activityID = activityID
        _shots = Query(filter: #Predicate<StoredShot> { $0.activityID == activityID })
        _records = Query(filter: #Predicate<StoredTargetPractice> { $0.activityID == activityID })
    }

    private struct Row: Identifiable {
        let block: TargetBlock
        let shots: [TargetShot]
        /// The block's first shot, counted from 1.
        let firstNumber: Int
        var id: String { block.id }

        var range: String {
            shots.count == 1 ? "Shot \(firstNumber)" : "Shots \(firstNumber)–\(firstNumber + shots.count - 1)"
        }

        var clubs: String {
            var seen: [String] = []
            for shot in shots where !seen.contains(shot.club) { seen.append(shot.club) }
            return seen.map(ClubMetrics.label).joined(separator: ", ")
        }
    }

    private func rows(_ ordered: [TargetShot], _ blocks: [TargetBlock]) -> [Row] {
        var number = 1
        return TargetPractice.group(ordered, into: blocks).map { group in
            defer { number += group.shots.count }
            return Row(block: group.block, shots: group.shots, firstNumber: number)
        }
    }

    var body: some View {
        let ordered = shots.inHitOrder.map {
            TargetShot(id: $0.id, club: $0.club, total: $0.total, totalSide: $0.totalSide)
        }
        let blocks = records.first?.blocks ?? TargetPractice.automaticBlocks(ordered)
        let rows = self.rows(ordered, blocks)
        let summaries = TargetPractice.summaries(ordered, blocks: blocks)
        List {
            Section {
                ForEach(rows) { row in
                    blockRow(row, isFirst: row.id == rows.first?.id, blocks: rows.map(\.block), ordered: ordered)
                }
            } header: {
                Text("Pin distances")
            } footer: {
                Text("TrackMan doesn't save the distance you picked, so enter it for each block. If you moved the pin without changing clubs, split the block.")
            }
            Section {
                if summaries.isEmpty {
                    Text("Enter a pin distance to see your misses.").foregroundStyle(.secondary)
                }
                ForEach(summaries) { TargetSummaryRow(summary: $0) }
            } header: {
                Text("Misses by distance")
            } footer: {
                if !summaries.isEmpty {
                    Text("Measured to where the ball finished, in yards. TrackMan doesn't say where on the green the pin was, so this assumes it was straight ahead.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.ground.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Misses by distance")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // The number pad has no return key. This is in the navigation bar
            // because a keyboard toolbar can go missing in a tab view once
            // another tab has shown the keyboard.
            if focused != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { focused = nil }
                }
            }
        }
    }

    private func blockRow(_ row: Row, isFirst: Bool, blocks: [TargetBlock], ordered: [TargetShot]) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.clubs).foregroundStyle(Theme.ink)
                Text(row.range).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            PinField(label: "Pin distance, \(row.range)", yards: row.block.pinYards) { yards in
                save(blocks.map { $0.id == row.id ? TargetBlock(firstShotID: $0.firstShotID, pinYards: yards) : $0 })
            }
            .focused($focused, equals: row.id)
            Text("yd").foregroundStyle(.secondary)
            Menu {
                if row.shots.count > 1 {
                    Menu("New distance from") {
                        ForEach(Array(row.shots.enumerated().dropFirst()), id: \.element.id) { offset, shot in
                            Button("Shot \(row.firstNumber + offset)") {
                                save(TargetPractice.split(blocks, at: shot.id, shots: ordered))
                            }
                        }
                    }
                }
                if !isFirst {
                    Button("Join with the block above") {
                        save(TargetPractice.join(blocks, removing: row.id, shots: ordered))
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle").foregroundStyle(Theme.pine)
            }
            .disabled(isFirst && row.shots.count < 2)
            .accessibilityLabel("Edit \(row.range)")
        }
    }

    private func save(_ blocks: [TargetBlock]) {
        StoredTargetPractice.record(for: activityID, in: context).blocks = blocks
        try? context.save()
    }
}

/// A whole-yard field that saves on every keystroke, so a typed distance is
/// never lost when the keyboard goes away.
private struct PinField: View {
    let label: String
    let yards: Double?
    let onChange: (Double?) -> Void
    @State private var text = ""

    var body: some View {
        TextField("–", text: $text)
            .keyboardType(.numberPad)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .frame(width: 56)
            .accessibilityLabel(label)
            .onAppear { text = Format.whole(yards).map(String.init) ?? "" }
            .onChange(of: text) {
                let typed = Double(text.trimmingCharacters(in: .whitespaces)).flatMap {
                    TargetPractice.pinRange.contains($0) ? $0 : nil
                }
                if typed != yards { onChange(typed) }
            }
    }
}

/// One pin distance: the typical miss and which way shots missed.
struct TargetSummaryRow: View {
    let summary: TargetSummary

    private var tendency: String {
        let long = Format.whole(abs(summary.medianLong)) ?? 0
        let side = Format.whole(abs(summary.medianRight)) ?? 0
        let depth = long == 0 ? "pin high" : "\(long) yd \(summary.medianLong < 0 ? "short" : "long")"
        let line = side == 0 ? "on line" : "\(side) yd \(summary.medianRight < 0 ? "left" : "right")"
        return "Middle shot: \(depth), \(line)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Format.yards(summary.pinYards) ?? "–").font(.headline).foregroundStyle(Theme.ink)
                    Text("\(summary.clubs.map(ClubMetrics.label).joined(separator: ", ")) · \(summary.shots) \(summary.shots == 1 ? "shot" : "shots")")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Format.yards(summary.typicalMiss) ?? "–").font(Theme.score(.title3)).foregroundStyle(Theme.pine)
                    Text("typical miss").font(.caption).foregroundStyle(.secondary)
                }
            }
            Text(tendency).font(.footnote).foregroundStyle(Theme.ink)
            Text("\(summary.short) short, \(summary.long) long · \(summary.left) left, \(summary.right) right")
                .font(.footnote).foregroundStyle(.secondary)
            Text("Within \(Int(TargetPractice.closeYards)) yd: \(summary.close) of \(summary.shots) (\(Format.percent(summary.closeShare) ?? "–"))")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
