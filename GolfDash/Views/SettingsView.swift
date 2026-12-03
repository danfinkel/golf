import SwiftData
import SwiftUI
import TrackManKit

struct SettingsView: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var social: SocialSession
    @AppStorage(AutoShare.roundsKey) private var autoShareRounds = false
    @AppStorage(AutoShare.sessionsKey) private var autoShareSessions = false
    @AppStorage(AutoShare.visibilityKey) private var autoShareVisibility = ""
    @AppStorage(LocalActivityFeed.showKey) private var showUnshared = true
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var sync: SyncService

    var body: some View {
        NavigationStack {
            Form {
                Section("TrackMan account") {
                    Text(session.displayName ?? "Signed in")
                }
                feedSection
                Section {
                    if let last = sync.lastSynced {
                        LabeledContent("Last synced") {
                            Text(last, format: .dateTime.month().day().hour().minute())
                        }
                    }
                    Button {
                        Task { await sync.sync(session: session, context: context, fullResync: true) }
                    } label: {
                        HStack {
                            Text("Full resync")
                            if sync.isSyncing {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(sync.isSyncing)
                } header: {
                    Text("Data")
                } footer: {
                    Text("Refresh fetches only new rounds and sessions. Full resync downloads your whole history again.")
                }
                Section {
                    Button("Sign out", role: .destructive) {
                        sync.clearCache(context: context)
                        Task {
                            await session.signOut()
                            dismiss()
                        }
                    }
                } footer: {
                    Text("Signing out removes your TrackMan tokens from the Keychain and deletes the cached data on this phone.")
                }
            }
            .onChange(of: autoShareRounds) { _, on in toggled(on) }
            .onChange(of: autoShareSessions) { _, on in toggled(on) }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder private var feedSection: some View {
        if let profile = social.profile {
            Section {
                Toggle("Show my unshared activity", isOn: $showUnshared)
            } header: {
                Text("Feed")
            } footer: {
                Text("Your finished rounds and practice sessions appear in your feed even before you share them, marked Only you. Tap Share on one to post it.")
            }
            Section {
                Toggle("Share new rounds", isOn: $autoShareRounds)
                Toggle("Share new practice sessions", isOn: $autoShareSessions)
                if autoShareRounds || autoShareSessions {
                    Picker("Who can see them", selection: visibility(default: profile.defaultVisibility)) {
                        ForEach(PostVisibility.allCases, id: \.self) { option in
                            Label(option.label, systemImage: option.symbol).tag(option)
                        }
                    }
                }
            } header: {
                Text("Auto-share")
            } footer: {
                Text(autoShareFooter)
            }
        } else {
            Section("Feed") {
                Text("Sign in on the Feed tab to share rounds and practice sessions automatically.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var autoShareFooter: String {
        guard autoShareRounds || autoShareSessions else {
            return "Post finished rounds and practice sessions to your feed as soon as they sync, without opening the share sheet."
        }
        let since = AutoShare.since.map { $0.formatted(.dateTime.month(.wide).day()) } ?? "today"
        return "Shares anything played from \(since) on, after it syncs. Your older history isn't posted. You can delete any post from the feed."
    }

    private func visibility(default fallback: PostVisibility) -> Binding<PostVisibility> {
        Binding {
            PostVisibility(rawValue: autoShareVisibility) ?? fallback
        } set: {
            autoShareVisibility = $0.rawValue
        }
    }

    private func toggled(_ on: Bool) {
        if on {
            AutoShare.switchedOn()
            Task { await social.autoShare(context: context) }
        } else {
            AutoShare.switchedOff()
        }
    }
}
