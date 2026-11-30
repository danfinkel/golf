import AuthenticationServices
import SwiftUI

/// The Feed tab. For now: sign in, pick a username, and see your profile.
/// The feed itself arrives in the next step.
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
                    SocialHomeView(profile: profile)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.ground.ignoresSafeArea())
            .navigationTitle("Feed")
        }
    }
}

struct SocialSignInView: View {
    @EnvironmentObject private var social: SocialSession
    @Environment(\.colorScheme) private var colorScheme
    @State private var busy = false
    @State private var email = ""
    @State private var code = ""
    @State private var codeSent = false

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

                if SocialConfig.emailCodeEnabled {
                    emailCodeForm
                }

                if !SocialConfig.appleSignInEnabled && SocialConfig.googleClientID == nil && !SocialConfig.emailCodeEnabled {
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

    private var emailCodeForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Email code (debug builds only)")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            TextField("you@example.com", text: $email)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
            if codeSent {
                TextField("6-digit code", text: $code)
                    .textContentType(.oneTimeCode)
                    .keyboardType(.numberPad)
                    .textFieldStyle(.roundedBorder)
                Button("Verify code") {
                    run { await social.verifyEmailCode(code, email: email) }
                }
                .buttonStyle(.bordered)
                .disabled(code.count < 6)
            } else {
                Button("Email me a code") {
                    run { codeSent = await social.sendEmailCode(to: email) }
                }
                .buttonStyle(.bordered)
                .disabled(!email.contains("@"))
            }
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

/// Placeholder until the feed lands: who you are signed in as.
struct SocialHomeView: View {
    @EnvironmentObject private var social: SocialSession
    let profile: SocialProfile

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(profile.displayName).font(.headline)
                    Text("@\(profile.username)").foregroundStyle(.secondary)
                }
            }
            Section {
                LabeledContent("New followers", value: profile.approveFollowers ? "Need your approval" : "Anyone can follow")
                LabeledContent("New posts", value: label(profile.defaultVisibility.rawValue))
            } header: {
                Text("Privacy")
            }
            Section {
                Text("Your feed, sharing and friends are coming next.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Button("Sign out of the feed", role: .destructive) { Task { await social.signOut() } }
            } footer: {
                Text("This signs out of the social feed only. Your TrackMan dashboards stay signed in.")
            }
        }
        .scrollContentBackground(.hidden)
    }

    private func label(_ raw: String) -> String {
        switch raw {
        case "only_me": return "Only me"
        case "everyone": return "Everyone"
        default: return "Followers"
        }
    }
}
