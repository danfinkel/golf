import SwiftData
import SwiftUI
import TrackManKit

/// Types in a round, for anyone without files or TrackMan, or changes one
/// typed in before. Only the score has to be filled in.
struct AddRoundView: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var sync: SyncService
    private let editing: StoredRound?
    /// Runs after the round is saved and this has closed.
    private let onSaved: () -> Void

    @State private var date: Date
    @State private var course: String
    @State private var holes: Int
    @State private var par: String
    @State private var score: String
    @State private var putts: String
    @State private var greens: String
    @State private var handicap = ""
    @State private var saving = false
    @State private var errorMessage: String?

    init(sync: SyncService, editing: StoredRound? = nil, onSaved: @escaping () -> Void = {}) {
        self.sync = sync
        self.editing = editing
        self.onSaved = onSaved
        let holes = editing?.holesPlayed ?? 18
        // Only the score against par is stored.
        let par = editing.flatMap { round in round.grossScore.flatMap { gross in round.toPar.map { gross - $0 } } }
        _date = State(initialValue: editing?.date ?? Date())
        _course = State(initialValue: editing?.courseName ?? "")
        _holes = State(initialValue: holes)
        _par = State(initialValue: "\(par ?? (holes == 9 ? 36 : 72))")
        _score = State(initialValue: editing?.grossScore.map { "\($0)" } ?? "")
        _putts = State(initialValue: editing?.putts.map { "\($0)" } ?? "")
        _greens = State(initialValue: editing?.greensInRegulation.map { "\($0)" } ?? "")
    }

    /// TrackMan keeps the handicap when syncing, and editing a round doesn't
    /// change one typed with it.
    private var asksHandicap: Bool {
        editing == nil && (session.state != .signedIn || session.isDemo || session.usesFiles)
    }

    private var round: TypedRound {
        TypedRound(date: date, course: course, holes: holes, par: number(par) ?? 0, score: number(score),
                   putts: number(putts), greens: number(greens),
                   handicap: asksHandicap ? TypedRound.handicap(from: handicap) : nil)
    }

    private func number(_ text: String) -> Int? { Int(text.trimmingCharacters(in: .whitespaces)) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                    LabeledContent("Course") {
                        TextField("Optional", text: $course)
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.words)
                            .accessibilityLabel("Course")
                            .accessibilityIdentifier("Course")
                    }
                    Picker("Holes", selection: $holes) {
                        Text("9").tag(9)
                        Text("18").tag(18)
                    }
                    .pickerStyle(.segmented)
                    field("Par", $par, prompt: "")
                    field("Score", $score, prompt: "Required")
                }
                Section {
                    field("Putts", $putts, prompt: "Optional")
                    field("Greens hit", $greens, prompt: "Optional")
                    if asksHandicap {
                        LabeledContent("Your handicap") {
                            TextField("Optional", text: $handicap)
                                .multilineTextAlignment(.trailing)
                                .keyboardType(.numbersAndPunctuation)
                                .accessibilityLabel("Your handicap")
                        }
                    }
                } header: {
                    Text("If you kept them")
                } footer: {
                    Text("Strokes gained and hole maps need every shot of a round, so a round typed in doesn't have them.")
                }
                if let errorMessage {
                    Text(errorMessage).foregroundStyle(.red)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: holes) { old, new in
                // Follow the holes, unless the par was changed.
                if par == (old == 9 ? "36" : "72") { par = new == 9 ? "36" : "72" }
            }
            .navigationTitle(editing == nil ? "Add a round" : "Edit round")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(saving || number(score) == nil)
                }
            }
        }
        .interactiveDismissDisabled(!score.isEmpty && editing == nil)
    }

    private func field(_ title: String, _ text: Binding<String>, prompt: String) -> some View {
        LabeledContent(title) {
            TextField(prompt, text: text)
                .multilineTextAlignment(.trailing)
                .keyboardType(.numberPad)
                .accessibilityLabel(title)
                .accessibilityIdentifier(title)
        }
    }

    private func save() {
        let round = round
        errorMessage = round.problem
        if asksHandicap, !handicap.trimmingCharacters(in: .whitespaces).isEmpty, round.handicap == nil {
            errorMessage = "Write the handicap as a number, like 12.4."
        }
        guard errorMessage == nil else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                if let editing {
                    try sync.update(editing, to: round, context: context)
                } else {
                    let added = try await sync.addOwn(round.result(), session: session, context: context)
                    guard added.rounds > 0 else {
                        errorMessage = "TrackMan already synced this round."
                        return
                    }
                }
                dismiss()
                onSaved()
            } catch {
                errorMessage = "Couldn't save the round: \(error.localizedDescription)"
            }
        }
    }
}

/// Edit and delete, on the page of a round the player typed in.
struct EditRoundButton: View {
    @EnvironmentObject private var sync: SyncService
    @EnvironmentObject private var router: TabRouter
    @Environment(\.modelContext) private var context
    let round: StoredRound
    @State private var editing = false
    @State private var confirmingDelete = false

    var body: some View {
        Menu {
            Button { editing = true } label: { Label("Edit round", systemImage: "pencil") }
            Button(role: .destructive) { confirmingDelete = true } label: { Label("Delete round", systemImage: "trash") }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("Edit or delete")
        .sheet(isPresented: $editing) {
            AddRoundView(sync: sync, editing: round).themed()
        }
        .alert("Delete this round?", isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive) { delete() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You typed this round in, so it can't be downloaded again.")
        }
    }

    /// Closes the pages showing the round first: a page can't outlive it.
    private func delete() {
        let id = round.id, sync = sync, context = context
        router.closePages()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            try? sync.deleteTyped(id, context: context)
        }
    }
}
