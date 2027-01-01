import SwiftData
import SwiftUI
import TrackManKit

struct SettingsView: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var social: SocialSession
    @AppStorage(AutoShare.roundsKey) private var autoShareRounds = false
    @AppStorage(AutoShare.sessionsKey) private var autoShareSessions = false
    @AppStorage(AutoShare.visibilityKey) private var autoShareVisibility = ""
    @AppStorage(CoachProvider.storageKey) private var coachProvider = CoachProvider.defaultValue.rawValue
    @AppStorage(GeminiConsent.storageKey) private var geminiConsent = 0
    @AppStorage(StrokesBaselineLevel.storageKey) private var strokesBaseline: StrokesBaselineLevel = .tour
    @AppStorage(StrokesDisplay.storageKey) private var strokesDisplay: StrokesDisplay = .strokesGained
    @State private var askingGeminiConsent = false
    @State private var showImport = false
    @State private var typingRound = false
    @State private var showLogin = false
    @State private var switchError: String?
    @State private var confirmingRemoval = false
    @State private var confirmingSignOut = false
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var sync: SyncService

    var body: some View {
        NavigationStack {
            Form {
                accountSection
                if !session.isDemo { sourceSection }
                FeedbackSection()
                feedSection
                appearanceSection
                strokesSection
                coachSection
                dataSection
                AboutSection()
                signOutSection
            }
            .onChange(of: coachProvider) { _, raw in
                if CoachProvider.chosen(raw).needsConsent && !GeminiConsent.isGranted(geminiConsent) {
                    askingGeminiConsent = true
                }
            }
            .sheet(isPresented: $askingGeminiConsent) {
                GeminiConsentSheet { allowed in
                    if !allowed { coachProvider = CoachProvider.onDevice.rawValue }
                }
            }
            .sheet(isPresented: $showImport) {
                ImportView(sync: sync).themed()
            }
            .sheet(isPresented: $typingRound) {
                AddRoundView(sync: sync).themed()
            }
            .sheet(isPresented: $showLogin) {
                loginSheet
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

    // Split out of `body`, which grew too big for the compiler to
    // type-check in reasonable time.
    @ViewBuilder private var accountSection: some View {
        if session.isDemo {
            Section {
                Text("Sample data")
            } header: {
                Text("Your golf")
            } footer: {
                Text("You're looking at made-up rounds and sessions. Tap Add mine at the top of Home to bring in your own, or Leave sample data below to start over.")
            }
        } else if !session.usesFiles {
            Section("TrackMan account") {
                Text(session.displayName ?? "Signed in")
            }
        }
    }

    private var loginSheet: some View {
        TrackManLoginSheet(
            onTokens: { tokens in
                showLogin = false
                Task {
                    do {
                        try await session.completeSignIn(with: tokens)
                        await sync.sync(session: session, context: context)
                    } catch {
                        switchError = error.localizedDescription
                    }
                }
            },
            onError: { error in
                showLogin = false
                switchError = error.localizedDescription
            }
        )
    }

    /// Which place data comes from, and what goes with it.
    private var sourceSection: some View {
        Section {
            Picker("Data source", selection: Binding(get: { session.dataSource }, set: { switchTo($0) })) {
                ForEach(DataSource.allCases) { source in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(source.title)
                        Text(source.detail).font(.footnote).foregroundStyle(.secondary)
                    }
                    .tag(source)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            .disabled(sync.isSyncing)
            if session.usesFiles {
                Button {
                    showImport = true
                } label: {
                    Label("Import files", systemImage: "doc.badge.plus")
                }
                Button {
                    typingRound = true
                } label: {
                    Label("Add a round by hand", systemImage: "square.and.pencil")
                }
            }
            if let switchError {
                Text(switchError).font(.footnote).foregroundStyle(.red)
            }
        } header: {
            Text("Data source")
        } footer: {
            Text(session.usesFiles
                 ? "Nothing is downloaded. Switching to TrackMan keeps what you've imported and adds your TrackMan history to it."
                 : "Switching to your own files stops syncing and keeps the rounds and sessions already on this phone.")
        }
    }

    /// To files at once; to TrackMan once there's a sign-in to sync with.
    private func switchTo(_ source: DataSource) {
        guard source != session.dataSource else { return }
        switchError = nil
        switch source {
        case .files:
            session.useFiles()
        case .trackMan:
            Task {
                if await session.useTrackMan() {
                    await sync.sync(session: session, context: context)
                } else {
                    showLogin = true
                }
            }
        }
    }

    @ViewBuilder private var dataSection: some View {
        if session.usesFiles { filesDataSection } else { syncDataSection }
        ExportSection()
    }

    private var filesDataSection: some View {
        Section {
            if let last = sync.lastSynced {
                LabeledContent("Last import") {
                    Text(last, format: .dateTime.month().day().hour().minute())
                }
            }
            Button("Remove imported data", role: .destructive) { confirmingRemoval = true }
                .confirmationDialog("Remove everything you imported?", isPresented: $confirmingRemoval, titleVisibility: .visible) {
                    Button("Remove imported data", role: .destructive) {
                        do { try sync.removeImported(context: context) } catch { switchError = error.localizedDescription }
                    }
                } message: {
                    Text("Rounds, sessions and handicaps from your files are deleted from this phone. Your files aren't touched, so you can import them again. Rounds you typed in stay, but their handicaps go.")
                }
        } header: {
            Text("Data")
        } footer: {
            Text("Anything TrackMan synced earlier stays.")
        }
    }

    private var syncDataSection: some View {
        Section {
            if let last = sync.lastSynced {
                LabeledContent("Last synced") {
                    Text(last, format: .dateTime.month().day().hour().minute())
                }
            }
            if let club = sync.courseClubData {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Course shot club data")
                    Text(club).font(.footnote).foregroundStyle(.secondary)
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
    }

    private var signOutSection: some View {
        Section {
            Button(session.isDemo ? "Leave sample data" : session.usesFiles ? "Erase data and start over" : "Sign out", role: .destructive) {
                // Files can't be downloaded again the way TrackMan data can.
                if session.usesFiles { confirmingSignOut = true } else { signOut() }
            }
            .confirmationDialog("Erase all rounds and sessions from this phone?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
                Button("Erase and start over", role: .destructive) { signOut() }
            }
        } footer: {
            Text(session.isDemo
                 ? "Removes the sample data and goes back to the first screen."
                 : session.usesFiles
                 ? "Deletes the golf data on this phone, rounds you typed in included, and goes back to the first screen. Your files aren't touched."
                 : "Signing out removes your TrackMan tokens from the Keychain and deletes the cached data on this phone.")
        }
    }

    private func signOut() {
        if session.isDemo { sync.clearSamples(context: context) } else { sync.clearCache(context: context) }
        Task {
            await session.signOut()
            dismiss()
        }
    }

    @ViewBuilder private var feedSection: some View {
        if let profile = social.profile {
            Section {
                NavigationLink {
                    SocialAccountView(profile: profile)
                } label: {
                    LabeledContent("Feed account", value: "@\(profile.username)")
                }
            } header: {
                Text("Feed")
            } footer: {
                Text("Your feed shows posts from golfers you follow. To share one of your own rounds or practice sessions, tap Share on its page.")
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
            ShareNetSection()
        } else {
            Section("Feed") {
                Text("Sign in on the Feed tab to post rounds and practice sessions and follow friends.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var strokesSection: some View {
        Section {
            Picker("Compare with", selection: $strokesBaseline) {
                ForEach(StrokesBaselineLevel.allCases) { Text($0.title).tag($0) }
            }
            Picker("Show as", selection: $strokesDisplay) {
                ForEach(StrokesDisplay.allCases) { Text($0.title).tag($0) }
            }
        } header: {
            Text("Strokes gained")
        } footer: {
            Text("Strokes gained counts the strokes you gain or lose on each shot against the golfer you pick. A tour pro is the usual yardstick; scratch or your own level reads closer to home. Handicap shows the handicap each part of your game plays to instead, whichever golfer is picked. The amateur levels are approximate.")
        }
    }

    private var coachSection: some View {
        Section {
            if CoachProvider.offered.count > 1 {
                Picker("Coach", selection: $coachProvider) {
                    ForEach(CoachProvider.offered) { option in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(option.title)
                            Text(option.detail).font(.footnote).foregroundStyle(.secondary)
                        }
                        .tag(option.rawValue)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(CoachProvider.onDevice.title)
                    Text(CoachProvider.onDevice.detail).font(.footnote).foregroundStyle(.secondary)
                }
            }
            if CoachProvider.chosen(coachProvider) == .onDevice, case .unavailable(let reason) = OnDeviceAI.status {
                Label(reason, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.secondary)
            }
            if GeminiConsent.isGranted(geminiConsent) {
                Button("Stop sending to Google Gemini", role: .destructive) {
                    geminiConsent = 0
                    coachProvider = CoachProvider.onDevice.rawValue
                }
            }
        } header: {
            Text("Ask the coach")
        } footer: {
            Text(CoachProvider.offered.count > 1
                 ? "Which AI answers questions on a round's or session's page. Both are free."
                 : "Answers questions on a round's or session's page. The coach is an AI and can get things wrong.")
        }
    }

    private var appearanceSection: some View {
        Section {
            ForEach(AppTheme.allCases) { theme in
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) { ThemeStore.shared.theme = theme }
                } label: {
                    ThemeRow(theme: theme, selected: Theme.current == theme)
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("Theme")
        } footer: {
            Text("Changes the app's colors and fonts. Light and dark mode follow your phone.")
        }
    }

    private var autoShareFooter: String {
        guard autoShareRounds || autoShareSessions else {
            return "Post finished rounds and practice sessions to your feed as soon as they sync, without opening the share sheet. Turning this on also shares the past week. Followers only see what you share."
        }
        let since = AutoShare.since.map { $0.formatted(.dateTime.month(.wide).day()) } ?? "a week ago"
        return "Shares anything played from \(since) on, after it syncs, so followers see your past week straight away. Older history isn't posted. You can delete any post from the feed."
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

/// One theme in the picker: its colors, its name in its own font, and a check
/// when it's the one in use.
private struct ThemeRow: View {
    let theme: AppTheme
    let selected: Bool

    var body: some View {
        let palette = theme.palette
        HStack(spacing: 14) {
            ZStack(alignment: .bottomTrailing) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(LinearGradient(colors: [palette.headerTop, palette.headerBottom],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 52, height: 40)
                HStack(spacing: 3) {
                    ForEach(Array([palette.pine, palette.fairway, palette.flag].enumerated()), id: \.offset) { _, color in
                        Circle().fill(color).frame(width: 10, height: 10)
                    }
                }
                .padding(5)
            }
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.15)))
            VStack(alignment: .leading, spacing: 2) {
                Text(theme.name)
                    .font(theme.condensedHeadings
                          ? Font.system(.headline, design: theme.design, weight: .bold).width(.condensed)
                          : Font.system(.headline, design: theme.design, weight: .bold))
                    .foregroundStyle(.primary)
                Text(theme.blurb)
                    .font(.system(.caption, design: theme.design))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if selected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(Theme.pine)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The Settings button, top right on every tab, so Settings (TrackMan, the
/// feed account, sharing, coach, theme and data) is one tap from anywhere.
struct SettingsButton: ViewModifier {
    @EnvironmentObject private var sync: SyncService
    @State private var showSettings = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "person.crop.circle")
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView(sync: sync)
                    .themed()
            }
    }
}

extension View {
    /// Adds the Settings button to a tab's top bar.
    func settingsButton() -> some View {
        modifier(SettingsButton())
    }
}
