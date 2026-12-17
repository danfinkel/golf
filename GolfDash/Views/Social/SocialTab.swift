import AuthenticationServices
import SwiftUI

/// The Feed tab: sign in, pick a username, then your feed.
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
                    SocialSignInView()
                case .needsProfile(let email):
                    ProfileSetupView(email: email)
                case .ready(let profile):
                    FeedView(profile: profile)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.ground.ignoresSafeArea())
            .navigationTitle("Feed")
            .settingsButton()
        }
    }
}

struct SocialSignInView: View {
    @EnvironmentObject private var social: SocialSession
    @Environment(\.colorScheme) private var colorScheme
    @State private var busy = false
    @State private var email = ""
    @State private var password = ""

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

    private var emailPasswordForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sign in with email")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            TextField("you@example.com", text: $email)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
            SecureField("Password (8+ characters)", text: $password)
                .textContentType(.password)
                .textFieldStyle(.roundedBorder)
            HStack {
                Button("Sign in") {
                    run { await social.signInWithPassword(email: email, password: password, create: false) }
                }
                .buttonStyle(.borderedProminent)
                Button("Create account") {
                    run { await social.signInWithPassword(email: email, password: password, create: true) }
                }
                .buttonStyle(.bordered)
            }
            .disabled(!email.contains("@") || password.count < 8)
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .disabled(busy)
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
    let email: String?
    @State private var username = ""
    @State private var displayName = ""
    @State private var saving = false

    var body: some View {
        Form {
            Section {
                TextField("Display name", text: $displayName)
                    .textContentType(.name)
                HStack(spacing: 2) {
                    Text("@").foregroundStyle(.secondary)
                    TextField("username", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: username) { _, new in
                            let cleaned = Username.normalized(new)
                            if cleaned != new { username = cleaned }
                        }
                }
            } header: {
                Text("Pick a username")
            } footer: {
                Text("Friends find you by username: 3 to 20 lowercase letters, numbers or underscores. New followers need your approval, and posts are visible to followers unless you choose otherwise.")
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
                    if saving { ProgressView() } else { Text("Continue") }
                }
                .disabled(saving || !Username.isValid(Username.normalized(username)) || displayName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Section {
                Button("Sign out", role: .destructive) { Task { await social.signOut() } }
            }
        }
        .scrollContentBackground(.hidden)
        .onAppear {
            if username.isEmpty, let email { username = Username.suggestion(from: email) }
        }
    }
}
