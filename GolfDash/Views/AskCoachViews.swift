import SwiftData
import SwiftUI
import TrackManKit

/// A card button that opens "Ask the coach" for a round or practice session.
struct AskCoachButton: View {
    let subject: CoachSubject
    @State private var showSheet = false

    var body: some View {
        // Nothing to offer on a phone that can't run the coach.
        if OnDeviceAI.isSupported || SocialConfig.geminiEnabled { button }
    }

    private var button: some View {
        Button {
            showSheet = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.title3)
                    .foregroundStyle(Theme.pine)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ask the coach").font(.headline).foregroundStyle(Theme.ink)
                    Text("Ask AI about this \(subject.noun), compared with your usual")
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
        .sheet(isPresented: $showSheet) {
            AskCoachSheet(subject: subject)
                .themed()
        }
    }
}

/// A short conversation with the coach (on-device or Gemini) about one round or session.
struct AskCoachSheet: View {
    @EnvironmentObject private var social: SocialSession
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    let subject: CoachSubject

    @AppStorage(CoachProvider.storageKey) private var providerRaw = CoachProvider.defaultValue.rawValue
    @State private var context: CoachService.Context?
    /// What the coach may look up. Kept for the chat, so it's read once.
    @State private var data: CoachData?
    @State private var suggestions: [String] = []
    @State private var messages: [CoachMessage] = []
    @State private var draft = ""
    @State private var asking = false
    @State private var errorMessage: String?
    @State private var questionsLeft: Int?
    @FocusState private var fieldFocused: Bool
    @AppStorage(GeminiConsent.storageKey) private var consentVersion = 0
    /// Shows the "Send to Google Gemini?" sheet.
    @State private var askingConsent = false
    /// The question waiting on that sheet's answer.
    @State private var pendingQuestion: String?

    /// Matches the server's limit: six follow-ups after the first question.
    private static let maxQuestions = 7

    private var provider: CoachProvider { CoachProvider.chosen(providerRaw) }

    private var socialSignedIn: Bool {
        switch social.state {
        case .ready, .needsProfile: return true
        default: return false
        }
    }

    private var signedIn: Bool { !provider.needsSignIn || socialSignedIn }

    /// Why the iPhone's own coach can't answer yet, such as Apple
    /// Intelligence being off. Nil when it can, or Gemini is picked.
    private var notReady: String? {
        guard provider == .onDevice, case .unavailable(let reason) = OnDeviceAI.status else { return nil }
        return reason
    }

    /// Ready to ask with the chosen model.
    private var ready: Bool { signedIn && notReady == nil }

    private var questionsAsked: Int { messages.filter { $0.role == .user }.count }
    private var canAsk: Bool {
        ready && context != nil && !asking && questionsAsked < Self.maxQuestions
            && (provider != .gemini || questionsLeft != 0)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if CoachProvider.offered.count > 1 { providerPicker }
                        intro
                        ForEach(messages) { message in
                            CoachBubble(message: message).id(message.id)
                        }
                        if asking {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Thinking…").foregroundStyle(.secondary)
                            }
                            .id("thinking")
                        }
                        if let errorMessage {
                            Label(errorMessage, systemImage: "exclamationmark.triangle")
                                .font(.footnote)
                                .foregroundStyle(Theme.flag)
                        }
                        if messages.isEmpty && ready {
                            suggestionList
                        }
                    }
                    .padding()
                }
                .onChange(of: messages.count) {
                    withAnimation { proxy.scrollTo(messages.last?.id, anchor: .bottom) }
                }
                .onChange(of: asking) {
                    if asking { withAnimation { proxy.scrollTo("thinking", anchor: .bottom) } }
                }
            }
            .background(Theme.ground.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) { inputBar }
            .navigationTitle("Ask the coach")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
                if !messages.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("New chat") {
                            messages = []
                            errorMessage = nil
                        }
                        .disabled(asking)
                    }
                }
            }
        }
        .task {
            let built = CoachService.context(for: subject, in: modelContext)
            context = built
            suggestions = built.suggestions
            if data == nil { data = CoachData(container: modelContext.container) }
            if needsConsent { askingConsent = true }
        }
        .onChange(of: providerRaw) {
            if needsConsent { askingConsent = true }
        }
        .sheet(isPresented: $askingConsent) {
            GeminiConsentSheet { allowed in
                let question = pendingQuestion
                pendingQuestion = nil
                if !allowed {
                    providerRaw = CoachProvider.onDevice.rawValue
                } else if let question {
                    send(question)
                }
            }
        }
    }

    /// Gemini is picked but the player hasn't allowed sending to Google yet.
    private var needsConsent: Bool {
        provider.needsConsent && !GeminiConsent.isGranted(consentVersion)
    }

    @ViewBuilder private var intro: some View {
        if !signedIn {
            VStack(alignment: .leading, spacing: 6) {
                Text("Sign in to use Gemini").font(.headline).foregroundStyle(Theme.ink)
                Text(SocialConfig.isConfigured
                     ? "Gemini goes through your D-Plane account from the Feed tab, which keeps a daily limit on questions. Sign in there, or pick On this iPhone above."
                     : "Gemini isn't set up in this build. Pick On this iPhone above.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
        } else if let notReady {
            VStack(alignment: .leading, spacing: 6) {
                Text("The coach isn't ready").font(.headline).foregroundStyle(Theme.ink)
                Text(notReady).font(.subheadline).foregroundStyle(.secondary)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
        } else if messages.isEmpty {
            Text("Ask anything about this \(subject.noun). The coach is an AI, not a person, and can get things wrong. It sees this \(subject.noun)'s numbers next to your recent averages\(canLookUp). \(provider.detail)")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var canLookUp: String {
        provider == .onDevice ? ", and can look up your other rounds and practice" : ", and answers from those"
    }

    private var providerPicker: some View {
        Picker("Coach", selection: $providerRaw) {
            ForEach(CoachProvider.offered) { option in
                Text(option.title).tag(option.rawValue)
            }
        }
        .pickerStyle(.segmented)
        .disabled(asking)
    }

    private var suggestionList: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(suggestions, id: \.self) { question in
                Button {
                    send(question)
                } label: {
                    Text(question)
                        .font(.subheadline)
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Capsule().strokeBorder(Theme.pine.opacity(0.5)))
                        .foregroundStyle(Theme.pine)
                }
                .buttonStyle(.plain)
                .disabled(!canAsk)
            }
        }
    }

    private var inputBar: some View {
        VStack(spacing: 4) {
            HStack(alignment: .bottom, spacing: 8) {
                TextField(questionsAsked == 0 ? "Ask about this \(subject.noun)" : "Ask a follow-up",
                          text: $draft, axis: .vertical)
                    .lineLimit(1...4)
                    .focused($fieldFocused)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
                    .disabled(!ready)
                    .onSubmit { send(draft) }
                Button {
                    send(draft)
                } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.title)
                }
                .disabled(!canAsk || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("Ask")
            }
            if let footnote {
                Text(footnote).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var footnote: String? {
        if questionsAsked >= Self.maxQuestions { return "That's the end of this chat. Tap New chat to start again." }
        if provider == .gemini, let questionsLeft { return questionsLeft == 1 ? "1 question left today" : "\(questionsLeft) questions left today" }
        return nil
    }

    private func send(_ text: String) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canAsk, !question.isEmpty, let context else { return }
        if needsConsent {
            pendingQuestion = question
            askingConsent = true
            return
        }
        draft = ""
        errorMessage = nil
        messages.append(CoachMessage(role: .user, content: String(question.prefix(2000))))
        asking = true
        let conversation = messages
        Task {
            defer { asking = false }
            do {
                let reply = try await CoachService.ask(provider: provider, client: social.client, subject: subject.kind,
                                                       context: context.full, compactContext: context.compact, data: data,
                                                       messages: conversation)
                messages.append(CoachMessage(role: .assistant, content: reply.answer, note: reply.note))
                if let left = reply.questionsLeftToday { questionsLeft = left }
            } catch {
                // Take the question back so it can be asked again.
                if messages.last?.role == .user { draft = messages.removeLast().content }
                errorMessage = error.localizedDescription
            }
        }
    }
}

private struct CoachBubble: View {
    let message: CoachMessage

    /// The coach may use **bold** or bullets; show inline Markdown, keep line breaks.
    private var formatted: AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: message.content, options: options)) ?? AttributedString(message.content)
    }

    var body: some View {
        let isUser = message.role == .user
        HStack {
            if isUser { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: 4) {
                Text(formatted)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .foregroundStyle(isUser ? Color.white : Theme.ink)
                    .background(isUser ? Theme.pine : Theme.card, in: RoundedRectangle(cornerRadius: 16))
                if let note = message.note {
                    Text(note).font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 14)
                }
            }
            if !isUser { Spacer(minLength: 40) }
        }
    }
}
