import SwiftData
import SwiftUI
import TrackManKit

/// Creates a routine, or edits one. Past runs keep the drills they were
/// graded with, so edits only change future grades.
struct RoutineEditorView: View {
    let routine: StoredRoutine?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var name: String
    @State private var drills: [Drill]
    @State private var picking = false
    @State private var editingIndex: Int?

    init(routine: StoredRoutine?) {
        self.routine = routine
        _name = State(initialValue: routine?.name ?? "")
        _drills = State(initialValue: routine?.drills ?? [])
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && !drills.isEmpty
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Name") {
                    TextField("For example: Tuesday range", text: $name)
                }
                Section {
                    ForEach(Array(drills.enumerated()), id: \.element.id) { index, drill in
                        Button {
                            editingIndex = index
                        } label: {
                            DrillRow(number: index + 1, drill: drill)
                        }
                        .buttonStyle(.plain)
                    }
                    .onMove { drills.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { drills.remove(atOffsets: $0) }
                    Button {
                        picking = true
                    } label: {
                        Label("Add drill", systemImage: "plus.circle.fill")
                    }
                } header: {
                    HStack {
                        Text("Drills, in the order you hit them")
                        Spacer()
                        if drills.count > 1 { EditButton().font(.footnote) }
                    }
                } footer: {
                    Text("Shots are matched to drills in this order by club, so hit them in order. Tap a drill to change it.")
                }
            }
            .navigationTitle(routine == nil ? "New routine" : "Edit routine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(!canSave)
                }
            }
            .sheet(isPresented: $picking) {
                DrillPickerView { drill in drills.append(drill) }
                    .themed()
            }
            .sheet(item: Binding(
                get: { editingIndex.map { IndexBox(index: $0) } },
                set: { editingIndex = $0?.index }
            )) { box in
                NavigationStack {
                    DrillEditorView(drill: drills[box.index], title: "Edit drill") { edited in
                        if drills.indices.contains(box.index) { drills[box.index] = edited }
                    }
                }
                .themed()
            }
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if let routine {
            routine.name = trimmed
            routine.drills = drills
        } else {
            context.insert(StoredRoutine(name: trimmed, drills: drills))
        }
        try? context.save()
        dismiss()
    }

    private struct IndexBox: Identifiable {
        let index: Int
        var id: Int { index }
    }
}

/// A drill's name, club and targets on one row.
struct DrillRow: View {
    var number: Int?
    let drill: Drill

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let number {
                Text("\(number)")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Theme.pine, in: Circle())
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(drill.name).font(.headline).foregroundStyle(Theme.ink)
                Text(drill.summary).font(.subheadline).foregroundStyle(.secondary)
                Text(drill.targets.map(\.label).joined(separator: " and "))
                    .font(.footnote).foregroundStyle(Theme.pine)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .padding(.vertical, 2)
    }
}

/// Pick a drill to add: make a new one, reuse one of yours, or start from
/// a ready-made drill.
struct DrillPickerView: View {
    let onPick: (Drill) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \StoredDrill.createdAt) private var saved: [StoredDrill]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        DrillEditorView(drill: Drill(name: "", club: "7Iron", shotCount: 10, targets: [.window(.carry, 150, plusMinus: 5)]),
                                        title: "New drill") { drill in
                            context.insert(StoredDrill(drill: drill))
                            try? context.save()
                            pick(drill)
                        }
                    } label: {
                        Label("Create a drill", systemImage: "square.and.pencil")
                    }
                } footer: {
                    Text("Drills you create are saved under My drills.")
                }
                if !saved.isEmpty {
                    Section("My drills") {
                        ForEach(saved) { stored in
                            if let drill = stored.drill {
                                Button { pick(drill) } label: { DrillRow(drill: drill) }
                                    .buttonStyle(.plain)
                                    .swipeActions {
                                        Button("Delete", role: .destructive) {
                                            context.delete(stored)
                                            try? context.save()
                                        }
                                    }
                            }
                        }
                    }
                }
                Section("Ready-made") {
                    ForEach(DrillLibrary.drills) { drill in
                        Button { pick(drill) } label: { DrillRow(drill: drill) }
                            .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("Add a drill")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func pick(_ drill: Drill) {
        onPick(drill.copy())
        dismiss()
    }
}

/// Edits one drill: name, club, ball count and up to three targets.
struct DrillEditorView: View {
    let title: String
    let onSave: (Drill) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var drill: Drill
    @State private var targets: [EditableTarget]
    @State private var knownClubs: [String] = DrillLibrary.clubs

    /// A target with a stable id while it is edited, so typing into one
    /// doesn't rebuild the rows.
    struct EditableTarget: Identifiable {
        let id = UUID()
        var target: DrillTarget
    }

    init(drill: Drill, title: String, onSave: @escaping (Drill) -> Void) {
        self.title = title
        self.onSave = onSave
        _drill = State(initialValue: drill)
        _targets = State(initialValue: drill.targets.map { EditableTarget(target: $0) })
    }

    private var canSave: Bool {
        !drill.name.trimmingCharacters(in: .whitespaces).isEmpty && !targets.isEmpty && drill.shotCount > 0
    }

    var body: some View {
        Form {
            Section("Drill") {
                TextField("Name, for example Stock 7 iron", text: $drill.name)
                Picker("Club", selection: $drill.club) {
                    ForEach(knownClubs, id: \.self) { club in
                        Text(ClubMetrics.label(club)).tag(club)
                    }
                }
                Stepper("\(drill.shotCount) balls", value: $drill.shotCount, in: 1...50)
            }
            ForEach($targets) { $entry in
                Section {
                    TargetEditor(target: $entry.target, club: drill.club)
                    if targets.count > 1 {
                        Button("Remove target", role: .destructive) {
                            targets.removeAll { $0.id == entry.id }
                        }
                    }
                } header: {
                    Text(targets.count > 1 ? "Target \((targets.firstIndex { $0.id == entry.id } ?? 0) + 1)" : "Target")
                } footer: {
                    Text(entry.target.label)
                }
            }
            if targets.count < 3 {
                Section {
                    Button {
                        targets.append(EditableTarget(target: .window(.carrySide, 0, plusMinus: 10)))
                    } label: {
                        Label("Add another target", systemImage: "plus")
                    }
                } footer: {
                    Text("With more than one target, a shot counts as a hit only when it meets all of them.")
                }
            }
            Section("Notes") {
                TextField("What to focus on", text: $drill.notes, axis: .vertical)
                    .lineLimit(1...4)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    var saved = drill
                    saved.name = saved.name.trimmingCharacters(in: .whitespaces)
                    saved.targets = targets.map(\.target)
                    onSave(saved)
                    dismiss()
                }
                .disabled(!canSave)
            }
        }
        .task { await loadClubs() }
    }

    /// The bag's clubs plus any others TrackMan has recorded for you.
    private func loadClubs() async {
        var descriptor = FetchDescriptor<StoredShot>()
        descriptor.propertiesToFetch = [\.club]
        let seen = Set(((try? context.fetch(descriptor)) ?? []).map(\.club)).subtracting(["Unknown"])
        let all = Set(DrillLibrary.clubs).union(seen).union([drill.club])
        knownClubs = all.filter { !BagMetrics.isPutter($0) }.sorted(by: DrillLibrary.bagOrder)
    }
}

/// One target: metric, kind and numbers, with the golfer's own median for
/// that club and metric to use as the goal.
private struct TargetEditor: View {
    @Binding var target: DrillTarget
    let club: String

    var body: some View {
        Picker("Measure", selection: $target.metric) {
            ForEach(ShotMetric.allCases, id: \.self) { metric in
                Text(metric.label).tag(metric)
            }
        }
        Picker("Goal", selection: $target.kind) {
            ForEach(DrillTarget.Kind.allCases, id: \.self) { kind in
                Text(kind.label).tag(kind)
            }
        }
        .pickerStyle(.segmented)
        numberField(target.kind == .window ? "Aim at" : "Value", value: $target.value)
        if target.kind == .window {
            numberField("Plus or minus", value: $target.tolerance)
        }
        MedianHint(club: club, metric: target.metric, current: target.value) { median in
            target.value = median
        }
    }

    private func numberField(_ label: String, value: Binding<Double>) -> some View {
        HStack {
            Text(label)
            Spacer()
            DecimalField(label: label, value: value)
                .frame(maxWidth: 110)
            if !target.metric.unit.isEmpty {
                Text(target.metric.unit).foregroundStyle(.secondary)
            }
        }
    }
}

/// A number field that updates its value on every keystroke, so a typed
/// number is never lost when the keyboard goes away without Return. Takes
/// "-" and "." mid-typing; outside changes (the "Use" button) show up too.
private struct DecimalField: View {
    let label: String
    @Binding var value: Double
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(label, text: $text)
            .keyboardType(.numbersAndPunctuation)
            .multilineTextAlignment(.trailing)
            .focused($focused)
            .onAppear { text = Self.format(value) }
            .onChange(of: text) {
                let cleaned = text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
                if let parsed = Double(cleaned), parsed != value { value = parsed }
            }
            .onChange(of: value) {
                // Only follow outside changes while the golfer isn't typing.
                if !focused, Double(text.replacingOccurrences(of: ",", with: ".")) != value { text = Self.format(value) }
            }
            .onChange(of: focused) {
                if !focused { text = Self.format(value) }
            }
    }

    static func format(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
    }
}

/// "Your median with 7 Iron: 147 yd" from your last 100 shots, with a
/// button to use it as the target.
private struct MedianHint: View {
    let club: String
    let metric: ShotMetric
    /// The target's value now; the button hides once it matches.
    let current: Double
    let onUse: (Double) -> Void
    @Query private var shots: [StoredShot]

    init(club: String, metric: ShotMetric, current: Double, onUse: @escaping (Double) -> Void) {
        self.club = club
        self.metric = metric
        self.current = current
        self.onUse = onUse
        var descriptor = FetchDescriptor<StoredShot>(
            predicate: #Predicate<StoredShot> { $0.club == club },
            sortBy: [SortDescriptor(\StoredShot.date, order: .reverse)]
        )
        descriptor.fetchLimit = 100
        _shots = Query(descriptor)
    }

    var body: some View {
        if let stats = Analysis.stats(shots.map(\.record), metric) {
            let median = (stats.median * pow(10, Double(metric.precision))).rounded() / pow(10, Double(metric.precision))
            HStack {
                Text("Your median with \(ClubMetrics.label(club)) is \(metric.format(stats.median)). Your typed value saves on its own.")
                    .font(.footnote).foregroundStyle(.secondary)
                Spacer()
                if abs(current - median) > 1e-9 {
                    // Borderless: in a Form, any other button style makes the
                    // whole row tappable.
                    Button("Aim at \(metric.format(median))") { onUse(median) }
                        .buttonStyle(.borderless)
                        .font(.footnote.weight(.semibold))
                }
            }
        }
    }
}
