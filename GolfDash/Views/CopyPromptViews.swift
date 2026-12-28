import SwiftData
import SwiftUI
import TrackManKit

/// A card button that turns what's on the page into a prompt for whichever
/// AI app the golfer uses. Works on every iPhone, since the app itself asks
/// no AI anything.
struct CopyPromptButton: View {
    let subject: PromptSubject
    @Environment(\.modelContext) private var modelContext
    /// Written when tapped, not each time the page draws.
    @State private var draft: PromptDraft?

    var body: some View {
        Button {
            draft = subject.draft(in: modelContext)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "doc.on.clipboard")
                    .font(.title3)
                    .foregroundStyle(Theme.pine)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Copy as an AI prompt").font(.headline).foregroundStyle(Theme.ink)
                    Text("Take this \(subject.noun) to the AI app you use")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding()
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Copy as an AI prompt")
        .sheet(item: $draft) { draft in
            PromptSheet(draft: draft)
                .themed()
        }
    }
}

/// Pick what to ask, read and edit the whole prompt, then copy or share it.
struct PromptSheet: View {
    let draft: PromptDraft
    @Environment(\.dismiss) private var dismiss
    @State private var picked: String
    /// Edited prompts by template, so switching templates keeps each edit.
    @State private var edits: [String: String] = [:]
    @State private var copied = false
    @FocusState private var editing: Bool

    init(draft: PromptDraft) {
        self.draft = draft
        _picked = State(initialValue: draft.templates[0].id)
    }

    private var original: String {
        draft.text(draft.templates.first { $0.id == picked } ?? draft.templates[0])
    }

    private var text: String { edits[picked] ?? original }

    private var editor: Binding<String> {
        Binding {
            text
        } set: { new in
            // The editor also writes back text nobody changed.
            guard new != text else { return }
            edits[picked] = new == original ? nil : new
            copied = false
        }
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Picker("What to ask", selection: $picked) {
                    ForEach(draft.templates) { Text($0.title).tag($0.id) }
                }
                .pickerStyle(.segmented)
                TextEditor(text: editor)
                    .font(.callout)
                    .foregroundStyle(Theme.ink)
                    .scrollContentBackground(.hidden)
                    .scrollDismissesKeyboard(.interactively)
                    .focused($editing)
                    .padding(8)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
                    .accessibilityLabel("Prompt")
                    .accessibilityIdentifier("Prompt")
                if !editing {
                    Text("Edit anything above. D-Plane doesn't send this anywhere; it goes where you paste or share it.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
            .background(Theme.ground.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) { actions }
            .navigationTitle("AI prompt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
                if edits[picked] != nil {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Reset") {
                            edits[picked] = nil
                            copied = false
                        }
                    }
                }
            }
        }
        .onChange(of: picked) { copied = false }
        .sensoryFeedback(.success, trigger: copied) { _, now in now }
    }

    private var actions: some View {
        HStack(spacing: 12) {
            Button {
                UIPasteboard.general.string = text
                copied = true
                editing = false
            } label: {
                Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            ShareLink(item: text) {
                Label("Share", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .controlSize(.large)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }
}
