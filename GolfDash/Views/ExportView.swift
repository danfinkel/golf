import SwiftData
import SwiftUI
import TrackManKit

/// Settings > Export your data.
struct ExportSection: View {
    @State private var showExport = false

    var body: some View {
        Section {
            Button {
                showExport = true
            } label: {
                Label("Export your data", systemImage: "square.and.arrow.up")
            }
            .sheet(isPresented: $showExport) { ExportView().themed() }
        } footer: {
            Text("It's your data. Save your rounds, shots, handicap and routines as files you can open anywhere.")
        }
    }
}

/// Writes the player's data to files, shows what's in them, and hands them
/// to the share sheet. Everything happens on the phone; the files go only
/// where the player sends them.
struct ExportView: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    /// Nil while the files are being written.
    @State private var files: [DataExport.File]?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                if let errorMessage {
                    Text(errorMessage).foregroundStyle(.red)
                } else if let files {
                    if files.isEmpty {
                        Text("There's nothing to export yet. Sync with TrackMan or import your files first.")
                            .foregroundStyle(.secondary)
                    } else {
                        fileSection(files)
                    }
                } else {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Preparing your files").foregroundStyle(.secondary)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { shareButton }
            .navigationTitle("Export your data")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task { await prepare() }
    }

    private func fileSection(_ files: [DataExport.File]) -> some View {
        Section {
            ForEach(files) { file in
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(file.name).font(.headline).foregroundStyle(Theme.ink)
                        Text(file.summary).font(.subheadline).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: file.name.hasSuffix(".csv") ? "tablecells" : "list.bullet.clipboard")
                        .foregroundStyle(Theme.pine)
                }
            }
        } header: {
            Text(session.isDemo ? "Your files (sample data)" : "Your files")
        } footer: {
            Text("CSV files open in Numbers, Excel or Google Sheets. This app can import practice shots, rounds, holes and handicap again. The files are made on this phone and go only where you send them. Feed posts aren't included.")
        }
    }

    @ViewBuilder private var shareButton: some View {
        if let files, !files.isEmpty {
            ShareLink(items: files.map(\.url)) {
                Text("Save or share").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding()
            .background(.bar)
        }
    }

    private func prepare() async {
        guard files == nil else { return }
        do {
            // The export reads the store itself, so save any edits first.
            try context.save()
            let container = context.container
            files = try await Task.detached(priority: .userInitiated) { try DataExport.write(from: container) }.value
        } catch {
            errorMessage = "Couldn't make the files: \(error.localizedDescription)"
        }
    }
}
