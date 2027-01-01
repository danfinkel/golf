import SwiftData
import SwiftUI
import TrackManKit
import UniformTypeIdentifiers

/// Brings in the player's own CSV files: pick them, check what was found,
/// then add it. Everything is read on the phone and nothing is uploaded.
struct ImportView: View {
    @EnvironmentObject private var session: AppSession
    @ObservedObject var sync: SyncService
    var doneTitle = "Done"
    /// Runs after a finished import is closed.
    var onImported: () -> Void = {}

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var choosing = false
    @State private var files: [ImportFile] = []
    @State private var result: ImportResult?
    @State private var units = ImportUnits()
    @State private var sessionDate = Date()
    @State private var reading = false
    @State private var saving = false
    @State private var errorMessage: String?
    @State private var summary: SyncService.ImportSummary?
    @State private var exampleURLs: [URL] = []
    @State private var showGarmin = true
    @State private var typingRound = false

    var body: some View {
        NavigationStack {
            List {
                if let summary {
                    doneSection(summary)
                } else if let result {
                    foundSections(result)
                } else {
                    introSections
                }
                if let errorMessage {
                    Text(errorMessage).foregroundStyle(.red)
                }
            }
            .onChange(of: units) { read(units: units) }
            .onChange(of: sessionDate) { read(units: result?.assumedUnits == nil ? nil : units) }
            .safeAreaInset(edge: .bottom) { mainButton }
            .navigationTitle("Import files")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if summary == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                }
            }
            .fileImporter(isPresented: $choosing,
                          allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText],
                          allowsMultipleSelection: true) { picked in
                switch picked {
                case .success(let urls): open(urls)
                case .failure(let error): errorMessage = error.localizedDescription
                }
            }
        }
        .interactiveDismissDisabled(result != nil)
        .sheet(isPresented: $typingRound) {
            AddRoundView(sync: sync) {
                dismiss()
                onImported()
            }
            .themed()
        }
        .task { exampleURLs = (try? ImportExamples.write()) ?? [] }
    }

    // MARK: Before choosing

    @ViewBuilder private var introSections: some View {
        Section {
            DisclosureGroup("Garmin R10", isExpanded: $showGarmin) {
                steps("In Garmin Golf, open a practice session.",
                      "Tap the share icon and save the file to Files.",
                      "Come back and choose it here. Garmin Golf needs to be in English.")
            }
            DisclosureGroup("Another launch monitor app") {
                steps("Look for Export or Share on a practice session, and pick CSV.",
                      "Save the file to Files.",
                      "Come back and choose it here. Clubs, distances and speeds are found by their column names.")
            }
            DisclosureGroup("My own spreadsheet") {
                steps("Use one of the kinds below, with a name at the top of each column.",
                      "Save or export it as a CSV, not as an Excel or Numbers file.",
                      "Save it to Files, then choose it here.")
            }
        } header: {
            Text("Where are your files from?")
        } footer: {
            Text("Your files are read on this phone and aren't uploaded.")
        }
        Section {
            Button {
                typingRound = true
            } label: {
                Label("Add a round by hand", systemImage: "square.and.pencil")
            }
        } header: {
            Text("No files?")
        } footer: {
            Text("All you need is the date and your score.")
        }
        Section {
            fileKind("Practice shots", "target", "One row per shot: club, carry, ball speed and anything else measured. Exports from launch monitor apps are matched by their column names.")
            fileKind("Rounds", "flag.fill", "One row per round: date, course, score, and stats like putts and greens.")
            fileKind("Holes", "list.number", "One row per hole: date, course, hole, par, score, putts.")
            fileKind("Handicap", "chart.line.downtrend.xyaxis", "A date and your handicap on each row.")
        } header: {
            Text("What you can import")
        } footer: {
            Text("Pick one CSV or several at once, in any mix. The app works out which is which from the column names.")
        }
        examplesSection("One small CSV of each kind, to copy the columns from.")
    }

    private func steps(_ texts: String...) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(texts.enumerated()), id: \.offset) { index, text in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(index + 1).").monospacedDigit()
                    Text(text)
                }
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func examplesSection(_ note: String) -> some View {
        if !exampleURLs.isEmpty {
            Section {
                ShareLink(items: exampleURLs) {
                    Label("Save example files", systemImage: "square.and.arrow.up")
                }
            } footer: {
                Text(note)
            }
        }
    }

    private func fileKind(_ title: String, _ symbol: String, _ detail: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(Theme.ink)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: symbol).foregroundStyle(Theme.pine)
        }
    }

    // MARK: Checking what was found

    @ViewBuilder private func foundSections(_ result: ImportResult) -> some View {
        Section("Files") {
            ForEach(result.files) { file in
                VStack(alignment: .leading, spacing: 2) {
                    Label(file.name, systemImage: file.problem == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(file.problem == nil ? Theme.pine : Color.orange)
                    Text(describe(file)).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        if result.files.contains(where: { $0.problem != nil }) {
            examplesSection("To fix a file, compare its column names with an example, save it as a CSV and choose it again.")
        }
        if !result.isEmpty {
            Section("Found") {
                if !result.sessions.isEmpty {
                    LabeledContent("Practice sessions", value: "\(result.sessions.count)")
                    LabeledContent("Shots", value: "\(result.shotCount)")
                }
                if !result.rounds.isEmpty { LabeledContent("Rounds", value: "\(result.rounds.count)") }
                if !result.handicaps.isEmpty { LabeledContent("Handicap updates", value: "\(result.handicaps.count)") }
                if let dates = dateRange(result) { LabeledContent("Dates", value: dates) }
                if let longest = longestCarry(result) { LabeledContent("Longest carry", value: longest) }
            }
        }
        if result.assumedUnits != nil {
            Section {
                Picker("Speeds", selection: $units.speed) {
                    Text("mph").tag(ImportUnits.Speed.mph)
                    Text("m/s").tag(ImportUnits.Speed.metersPerSecond)
                    Text("km/h").tag(ImportUnits.Speed.kilometersPerHour)
                }
                Picker("Distances", selection: $units.distance) {
                    Text("Yards").tag(ImportUnits.Distance.yards)
                    Text("Meters").tag(ImportUnits.Distance.meters)
                }
            } header: {
                Text("Units")
            } footer: {
                Text("Some columns don't say what they're measured in. This is our best guess from the numbers.")
            }
        }
        if result.needsSessionDate {
            Section {
                DatePicker("Practice date", selection: $sessionDate, in: ...Date(), displayedComponents: .date)
            } footer: {
                Text("The shots don't have dates. When did you hit them?")
            }
        }
        Section {
            Button("Choose different files") { choose() }
        }
    }

    private func describe(_ file: ImportResult.FileReport) -> String {
        if let problem = file.problem { return problem }
        let noun: String
        switch file.kind {
        case .shots: noun = file.rows == 1 ? "practice shot" : "practice shots"
        case .rounds: noun = file.rows == 1 ? "round" : "rounds"
        case .holes: noun = file.rows == 1 ? "hole" : "holes"
        case .handicap, nil: noun = file.rows == 1 ? "handicap update" : "handicap updates"
        }
        let skipped = file.skipped == 0 ? "" : ". Skipped \(file.skipped) \(file.skipped == 1 ? "row" : "rows") without usable numbers or dates"
        let source = file.source.map { "\($0.name): " } ?? ""
        return "\(source)\(file.rows) \(noun)\(skipped)"
    }

    private func dateRange(_ result: ImportResult) -> String? {
        let dates = result.sessions.compactMap(\.activity.date) + result.rounds.compactMap(\.date) + result.handicaps.compactMap(\.date)
        guard let first = dates.min(), let last = dates.max() else { return nil }
        let style = Date.FormatStyle.dateTime.month(.abbreviated).day().year()
        let from = first.formatted(style), to = last.formatted(style)
        return from == to ? from : "\(from) to \(to)"
    }

    private func longestCarry(_ result: ImportResult) -> String? {
        let carries = result.sessions.flatMap(\.strokes).compactMap { $0.measurement?.carry }
        return Format.yards(carries.max().map(Units.yards(fromMeters:)))
    }

    // MARK: Done

    private func doneSection(_ summary: SyncService.ImportSummary) -> some View {
        Section {
            Label("Import finished", systemImage: "checkmark.circle.fill")
                .font(.headline)
                .foregroundStyle(Theme.pine)
            if summary.sessions > 0 {
                LabeledContent("Practice sessions added", value: "\(summary.sessions)")
                LabeledContent("Shots added", value: "\(summary.shots)")
            }
            if summary.rounds > 0 { LabeledContent("Rounds added", value: "\(summary.rounds)") }
            if summary.handicaps > 0 { LabeledContent("Handicap updates added", value: "\(summary.handicaps)") }
            if summary.alreadyHere > 0 { LabeledContent("Already in the app", value: "\(summary.alreadyHere)") }
        } footer: {
            Text("Add more any time from Settings. Importing a file again doesn't add anything twice.")
        }
    }

    private var mainButton: some View {
        Button {
            if summary != nil {
                dismiss()
                onImported()
            } else if let result, !result.isEmpty {
                save(result)
            } else {
                choose()
            }
        } label: {
            Group {
                if reading || saving {
                    ProgressView()
                } else if summary != nil {
                    Text(doneTitle)
                } else if let result, !result.isEmpty {
                    Text("Import")
                } else {
                    Text("Choose files")
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(reading || saving)
        .padding()
        .background(.bar)
    }

    // MARK: Work

    private func choose() {
        errorMessage = nil
        #if DEBUG
        // The acceptance test can't drive the system file picker, so there
        // the button takes the example files.
        if UserDefaults.standard.bool(forKey: "importGarminExample") {
            files = [ImportExamples.garmin]
            read(units: nil)
            return
        }
        if UserDefaults.standard.bool(forKey: "importExamples") {
            files = ImportExamples.files
            read(units: nil)
            return
        }
        #endif
        choosing = true
    }

    private func open(_ urls: [URL]) {
        var opened: [ImportFile] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                opened.append(ImportFile(name: url.lastPathComponent, text: CSVTable.text(from: data) ?? ""))
            } catch {
                errorMessage = "Couldn't open \(url.lastPathComponent): \(error.localizedDescription)"
            }
        }
        guard !opened.isEmpty else { return }
        files = opened
        read(units: nil)
    }

    /// Reads the files off the main thread. `units` is the player's choice,
    /// or nil to work them out.
    private func read(units chosen: ImportUnits?) {
        // Setting the pickers to the guess comes back here; nothing to redo.
        if let chosen, chosen == result?.assumedUnits, result?.needsSessionDate != true { return }
        let files = files
        let options = ImportOptions(units: chosen, sessionDate: sessionDate)
        reading = true
        Task {
            let found = await Task.detached(priority: .userInitiated) { CSVImporter.read(files, options: options) }.value
            result = found
            if let assumed = found.assumedUnits { units = assumed }
            reading = false
        }
    }

    private func save(_ result: ImportResult) {
        saving = true
        errorMessage = nil
        Task {
            // Lets the button show progress before the work starts.
            await Task.yield()
            do {
                summary = try await sync.addOwn(result, session: session, context: context)
            } catch {
                errorMessage = "Couldn't save the import: \(error.localizedDescription)"
            }
            saving = false
        }
    }
}
