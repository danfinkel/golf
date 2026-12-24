import AuthenticationServices
import SwiftUI

/// The Feed tab: an age check, sign in, pick a username, then your feed.
struct SocialTab: View {
    @EnvironmentObject private var social: SocialSession

    var body: some View {
        NavigationStack {
            Group {
                switch social.state {
                case .unavailable:
                    ContentUnavailableView("Feed not set up",
                                           systemImage: "person.2.slash",
                                           description: Text("Add the Supabase project to Config/Social.xcconfig."))
                case .loading:
                    ProgressView()
                case .signedOut:
                    FeedAgeGate { SocialSignInView() }
                case .needsProfile(let email):
                    FeedAgeGate { ProfileSetupView(email: email) }
                case .ready(let profile):
                    FeedAgeGate { FeedView(profile: profile) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.ground.ignoresSafeArea())
            .navigationTitle("Feed")
            .settingsButton()
            .tabRoot()
        }
    }
}

struct SocialSignInView: View {
    @EnvironmentObject private var social: SocialSession
    @Environment(\.colorScheme) private var colorScheme
    @State private var busy = false
    @State private var email = ""
    @State private var password = ""
    /// New golfers far outnumber returning ones here, so start on Create.
    @State private var emailMode: EmailMode = .create
    @State private var showReset = false
    @FocusState private var focus: Field?

    private enum Field { case email, password }

    enum EmailMode: String, CaseIterable, Identifiable {
        case create, signIn
        var id: Self { self }
        var title: String { self == .create ? "Create account" : "Sign in" }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: "person.2.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(Theme.pine)
                    .padding(.top, 32)
                Text("Share rounds with friends")
                    .font(Theme.display(.title2))
                    .foregroundStyle(Theme.ink)
                Text("Post a summary of a round or practice session, follow friends and trade kudos. Your shots stay on this phone.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                Text("The Feed has its own account, separate from your TrackMan sign-in. Friends can only find you once you've made one.")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)

                VStack(spacing: 12) {
                    if SocialConfig.appleSignInEnabled {
                        SignInWithAppleButton(.signIn) { request in
                            social.prepare(request)
                        } onCompletion: { result in
                            Task { await social.completeAppleSignIn(result) }
                        }
                        .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                        .frame(height: 50)
                    }
                    if SocialConfig.googleClientID != nil {
                        Button {
                            run { await social.signInWithGoogle() }
                        } label: {
                            Label("Sign in with Google", systemImage: "g.circle.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    }
                }
                .disabled(busy)

                if SocialConfig.emailPasswordEnabled {
                    emailPasswordForm
                }

                if !SocialConfig.appleSignInEnabled && SocialConfig.googleClientID == nil && !SocialConfig.emailPasswordEnabled {
                    Text("Sign-in isn't set up in this build yet.")
                        .foregroundStyle(.secondary)
                }

                Text(LocalizedStringKey(Self.rulesNote))
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)

                if let message = social.errorMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(24)
        }
    }

    /// Markdown, so the two page names are links.
    private static let rulesNote = """
        By making an account you agree to the [Feed rules](\(AppLinks.communityRules.absoluteString)): \
        no offensive or abusive posts, comments or names. \
        The [privacy policy](\(AppLinks.privacyPolicy.absoluteString)) says what the Feed stores.
        """

    private var emailPasswordForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Account", selection: $emailMode) {
                ForEach(EmailMode.allCases) { mode in Text(mode.title).tag(mode) }
            }
            .pickerStyle(.segmented)
            .onChange(of: emailMode) { social.errorMessage = nil }

            TextField("Email", text: $email)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.next)
                .focused($focus, equals: .email)
                .onSubmit { focus = .password }
                .textFieldStyle(.roundedBorder)
            SecureField(emailMode == .create ? "New password (8+ characters)" : "Password", text: $password)
                .textContentType(emailMode == .create ? .newPassword : .password)
                .submitLabel(.go)
                .focused($focus, equals: .password)
                .onSubmit { if canSubmit { submitEmail() } }
                .textFieldStyle(.roundedBorder)

            Button(action: submitEmail) {
                Group {
                    if busy { ProgressView() } else { Text(emailMode.title) }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!canSubmit)

            if emailMode == .signIn {
                Button("Forgot password?") {
                    focus = nil
                    social.errorMessage = nil
                    showReset = true
                }
                .font(.subheadline)
                .frame(maxWidth: .infinity)
            }

            Text(emailMode == .create
                 ? "Use any email and a new password. Next you'll pick a username friends can find you by."
                 : "Use the email and password you made your Feed account with.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .disabled(busy)
        .sheet(isPresented: $showReset) {
            PasswordResetView(email: email).themed()
        }
    }

    private var canSubmit: Bool {
        !busy && email.contains("@") && password.count >= 8
    }

    private func submitEmail() {
        focus = nil
        let create = emailMode == .create
        run { await social.signInWithPassword(email: email, password: password, create: create) }
    }

    private func run(_ work: @escaping () async -> Void) {
        busy = true
        Task {
            await work()
            busy = false
        }
    }
}

struct ProfileSetupView: View {
    @EnvironmentObject private var social: SocialSession
    @EnvironmentObject private var session: AppSession
    let email: String?
    @State private var username = ""
    @State private var displayName = ""
    @State private var saving = false
    /// True or false once checked; nil while typing or when it couldn't check.
    @State private var available: Bool?
    /// The last username filled in for you. The suggestion follows your name
    /// until you type a different username.
    @State private var suggested = ""

    private var cleaned: String { Username.normalized(username) }
    private var canContinue: Bool {
        !saving && Username.isValid(cleaned) && available != false
            && !displayName.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        Form {
            Section {
                TextField("Your name", text: $displayName)
                    .textContentType(.name)
                    .onChange(of: displayName) { _, new in
                        guard username.isEmpty || username == suggested else { return }
                        let suggestion = Username.suggestion(from: new)
                        guard suggestion.count >= 3 else { return }
                        suggested = suggestion
                        username = suggestion
                    }
                HStack(spacing: 2) {
                    Text("@").foregroundStyle(.secondary)
                    TextField("username", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: username) { _, new in
                            let cleaned = Username.normalized(new)
                            if cleaned != new { username = cleaned }
                        }
                    availabilityBadge
                }
            } header: {
                Text("How friends will see you")
            } footer: {
                Text("Friends find you by your name or @username. Usernames are 3 to 20 lowercase letters, numbers or underscores. You approve new followers, and nothing is posted until you share it.")
            }
            if let message = social.errorMessage {
                Section { Text(message).foregroundStyle(.red) }
            }
            Section {
                Button {
                    saving = true
                    Task {
                        _ = await social.createProfile(username: username, displayName: displayName)
                        saving = false
                    }
                } label: {
                    HStack {
                        Spacer()
                        if saving { ProgressView() } else { Text("Join the Feed").bold() }
                        Spacer()
                    }
                }
                .disabled(!canContinue)
            }
            Section {
                Button("Use a different account") { Task { await social.signOut() } }
                    .font(.footnote)
            } footer: {
                if let email { Text("Signed in as \(email)") }
            }
        }
        .scrollContentBackground(.hidden)
        .onAppear {
            if displayName.isEmpty, !session.isDemo, let name = session.displayName {
                displayName = name
            }
            if username.isEmpty, let email {
                suggested = Username.suggestion(from: email)
                username = suggested
            }
        }
        .task(id: cleaned) {
            available = nil
            guard Username.isValid(cleaned) else { return }
            // Wait for typing to pause before checking.
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            let result = await social.isUsernameAvailable(cleaned)
            guard !Task.isCancelled else { return }
            available = result
        }
    }

    @ViewBuilder
    private var availabilityBadge: some View {
        if !cleaned.isEmpty && !Username.isValid(cleaned) {
            Text(cleaned.count < 3 ? "Too short" : "Not allowed")
                .font(.caption).foregroundStyle(.secondary)
        } else if available == true {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.pine)
                .accessibilityLabel("Available")
        } else if available == false {
            Text("Taken").font(.caption.weight(.semibold)).foregroundStyle(.red)
        }
    }
}
