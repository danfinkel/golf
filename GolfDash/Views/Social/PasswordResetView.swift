import SwiftUI

/// Forgot password: asks for the account's email, then for the code we
/// emailed and a new password. A code rather than a link, so it works
/// when the email is opened on another device.
struct PasswordResetView: View {
    @EnvironmentObject private var social: SocialSession
    @Environment(\.dismiss) private var dismiss
    @State private var email: String
    @State private var codeSent = false
    @State private var code = ""
    @State private var password = ""
    @State private var busy = false
    @State private var errorMessage: String?
    @State private var resent = false

    init(email: String) {
        _email = State(initialValue: email)
    }

    private var cleanedEmail: String { email.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        NavigationStack {
            Form {
                if codeSent { codeSections } else { emailSections }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.ground.ignoresSafeArea())
            .disabled(busy)
            .navigationTitle("Reset password")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        Task {
                            await social.cancelPasswordReset()
                            dismiss()
                        }
                    }
                    .disabled(busy)
                }
            }
        }
        // Cancel tidies up after a half-finished reset; a swipe wouldn't.
        .interactiveDismissDisabled(codeSent || busy)
    }

    // MARK: Step 1

    @ViewBuilder private var emailSections: some View {
        Section {
            TextField("Email", text: $email)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityLabel("Account email")
        } footer: {
            Text("The email you made your Feed account with. We'll send it a code for choosing a new password.")
        }
        errorSection
        Section {
            submitButton("Email me a code", enabled: cleanedEmail.contains("@")) {
                try await social.sendPasswordResetCode(to: cleanedEmail)
                codeSent = true
            }
        }
    }

    // MARK: Step 2

    @ViewBuilder private var codeSections: some View {
        Section {
            TextField("Code from the email", text: $code)
                .textContentType(.oneTimeCode)
                .keyboardType(.numberPad)
                .accessibilityLabel("Code from the email")
                .onChange(of: code) { _, new in
                    // Supabase codes are 6 to 10 digits, by project setting.
                    let kept = String(new.filter(\.isNumber).prefix(10))
                    if kept != new { code = kept }
                }
            SecureField("New password (8+ characters)", text: $password)
                .textContentType(Self.newPasswordType)
        } footer: {
            // Supabase won't say whether the account exists, so "if".
            Text("If \(cleanedEmail) has a Feed account, a code is on its way. It can take a few minutes; check spam too.")
        }
        errorSection
        Section {
            submitButton("Save password", enabled: code.count >= 6 && password.count >= 8) {
                try await social.resetPassword(email: cleanedEmail, code: code, newPassword: password)
                dismiss()
            }
        } footer: {
            Text("This signs you in here, and out on any other phone.")
        }
        Section {
            Button("Send another code") {
                run {
                    try await social.sendPasswordResetCode(to: cleanedEmail)
                    code = ""
                    resent = true
                }
            }
            Button("Use a different email") {
                Task {
                    await social.cancelPasswordReset()
                    code = ""
                    errorMessage = nil
                    resent = false
                    codeSent = false
                }
            }
        } footer: {
            if resent { Text("Sent. Use the code in the newest email.") }
        }
        .font(.footnote)
    }

    // MARK: Pieces

    /// The simulator's strong password sheet swallows what the acceptance
    /// tests type, so the made-up feed goes without it.
    private static var newPasswordType: UITextContentType? {
        #if DEBUG
        if SampleFeed.isOn { return nil }
        #endif
        return .newPassword
    }

    @ViewBuilder private var errorSection: some View {
        if let errorMessage {
            Section { Text(errorMessage).foregroundStyle(.red) }
        }
    }

    private func submitButton(_ title: String, enabled: Bool, action: @escaping () async throws -> Void) -> some View {
        Button {
            run(action)
        } label: {
            Group {
                if busy { ProgressView() } else { Text(title).bold() }
            }
            .frame(maxWidth: .infinity)
        }
        .disabled(!enabled)
    }

    private func run(_ work: @escaping () async throws -> Void) {
        busy = true
        errorMessage = nil
        resent = false
        Task {
            do { try await work() } catch { errorMessage = error.localizedDescription }
            busy = false
        }
    }
}
