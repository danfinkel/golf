import SwiftUI

/// The Settings row that opens the feedback form.
struct FeedbackSection: View {
    var body: some View {
        Section {
            NavigationLink {
                FeedbackView()
            } label: {
                Label("Send feedback", systemImage: "bubble.left.and.text.bubble.right")
            }
        } footer: {
            Text("Something wrong, or an idea? Tell us. You don't need an account.")
        }
    }
}

/// A short form for problems and ideas. Shows everything that gets sent.
struct FeedbackView: View {
    @EnvironmentObject private var social: SocialSession
    @Environment(\.dismiss) private var dismiss
    @State private var kind = FeedbackService.Kind.bug
    @State private var message = ""
    @State private var email = ""
    @State private var busy = false
    @State private var sent = false
    @State private var errorMessage: String?
    /// Under-13s can write to us, but we don't take their email address.
    private let askForEmail = !FeedAgeStore.isBlocked

    private var cleanedMessage: String { message.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var cleanedEmail: String { email.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        Group {
            if sent { thanks } else { form }
        }
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle("Send feedback")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var form: some View {
        Form {
            Section {
                Picker("Kind", selection: $kind) {
                    ForEach(FeedbackService.Kind.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                TextField(kind == .bug ? "What happened, and what did you expect?" : "What would you like D-Plane to do?",
                          text: $message, axis: .vertical)
                    .lineLimit(5...12)
                    .accessibilityIdentifier("feedbackMessage")
                    .onChange(of: message) { _, new in
                        if new.count > FeedbackService.maxLength { message = String(new.prefix(FeedbackService.maxLength)) }
                    }
            }
            if askForEmail {
                Section {
                    TextField("Email (optional)", text: $email)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } footer: {
                    Text("Only if you'd like a reply. Leave it out if you're under 13.")
                }
            }
            Section {
                LabeledContent("D-Plane", value: FeedbackService.appVersion)
                LabeledContent("iOS", value: FeedbackService.iOSVersion)
                Link("Privacy policy", destination: AppLinks.privacyPolicy)
            } header: {
                Text("Sent with your message")
            } footer: {
                Text("None of your golf data is sent. We may copy your message, never your email, to D-Plane's public list of issues on GitHub.")
            }
            if let errorMessage {
                Section { Text(errorMessage).foregroundStyle(.red) }
            }
            Section {
                Button(action: send) {
                    Group {
                        if busy { ProgressView() } else { Text("Send").bold() }
                    }
                    .frame(maxWidth: .infinity)
                }
                .disabled(cleanedMessage.isEmpty)
            }
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .disabled(busy)
    }

    private var thanks: some View {
        ContentUnavailableView {
            Label("Thanks, we got it", systemImage: "checkmark.circle")
        } description: {
            Text(cleanedEmail.isEmpty ? "We read every message." : "We read every message, and will write to \(cleanedEmail) if we have an answer or a question.")
        } actions: {
            Button("Back to Settings") { dismiss() }.buttonStyle(.borderedProminent)
        }
    }

    private func send() {
        busy = true
        errorMessage = nil
        Task {
            do {
                try await FeedbackService.send(kind, message: cleanedMessage,
                                               email: cleanedEmail.isEmpty ? nil : cleanedEmail, client: social.client)
                sent = true
            } catch {
                errorMessage = error.localizedDescription
            }
            busy = false
        }
    }
}
