import SwiftUI
import TrackManKit

/// A short description of the round's course, above the round summary.
/// Written from the scorecard (pars, lengths, stroke index) by code, then
/// reworded on the phone with Apple Intelligence where it's available. Each
/// course is written once and saved, so every round there shows the same
/// text. Below it, an overview from Wikipedia and OpenStreetMap, written
/// once per course on the server and shared by every player, with links to
/// its sources. It loads by itself once the player is signed in and has
/// allowed Gemini; otherwise a button asks first.
struct CourseSummaryCard: View {
    let round: StoredRound
    @EnvironmentObject private var social: SocialSession
    @ObservedObject private var store = CourseSummaryStore.shared
    @AppStorage(GeminiConsent.storageKey) private var consentVersion = 0
    @State private var lookingUp = false
    @State private var errorMessage: String?
    @State private var askingConsent = false

    /// Built when the card is made, so the card is there on the first
    /// frame. An empty view never runs its `.task`, so this can't wait for one.
    @State private var profile: CourseProfile?

    init(round: StoredRound) {
        self.round = round
        _profile = State(initialValue: CourseProfile(courseName: round.courseName, teeName: round.teeName, holes: round.holes))
    }

    private var entry: CourseSummaryEntry? { profile.flatMap { store.entry(for: $0.key) } }

    var body: some View {
        if let profile {
            card(profile)
                .task(id: profile.key) {
                    await load(profile)
                    await lookUpQuietly(profile)
                }
                .sheet(isPresented: $askingConsent) {
                    GeminiConsentSheet { allowed in
                        if allowed { lookUp() }
                    }
                }
        }
    }

    private func card(_ profile: CourseProfile) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(entry?.reworded == true ? "About the course · Apple Intelligence" : "About the course", systemImage: "flag")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.pine)
            Text(entry?.text ?? profile.summary)
                .font(.subheadline)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("courseSummary")
            // Gemini writes the overview, so it goes when Gemini is off.
            if SocialConfig.geminiEnabled { webSection(profile) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder private func webSection(_ profile: CourseProfile) -> some View {
        if let web = entry?.web {
            Divider().padding(.vertical, 4)
            Label("From Wikipedia and OpenStreetMap · Gemini", systemImage: "globe")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            if let overview = web.overview {
                Text(overview)
                    .font(.subheadline)
                    .foregroundStyle(Theme.ink)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("No Wikipedia or OpenStreetMap facts found for this course.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button(lookingUp ? "Looking it up…" : "Try again") { lookUp() }
                    .font(.footnote.weight(.semibold))
                    .tint(Theme.pine)
                    .disabled(lookingUp)
            }
            if !web.sources.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(web.sources.prefix(5), id: \.self) { source in
                        if let url = URL(string: source.uri), url.scheme == "https" {
                            Link(destination: url) {
                                Label(source.title, systemImage: "link")
                                    .font(.caption)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }
        } else {
            Button {
                lookUp()
            } label: {
                if lookingUp {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Looking it up…")
                    }
                } else {
                    Label("Look it up on Wikipedia and OpenStreetMap", systemImage: "globe")
                }
            }
            .font(.footnote.weight(.semibold))
            .tint(Theme.pine)
            .disabled(lookingUp)
            .padding(.top, 2)
        }
        if let errorMessage {
            Label(errorMessage, systemImage: "exclamationmark.triangle")
                .font(.footnote)
                .foregroundStyle(Theme.flag)
        }
    }

    private func load(_ built: CourseProfile) async {
        let key = built.key
        // Written already, from at least as many holes.
        if let saved = store.entry(for: key), saved.holes >= built.holes.count,
           saved.reworded || !OnDeviceAI.isAvailable {
            return
        }
        store.saveText(built.summary, reworded: false, holes: built.holes.count, for: key)
        if let better = await OnDeviceAI.courseSummary(built), !Task.isCancelled {
            store.saveText(better, reworded: true, holes: built.holes.count, for: key)
        }
    }

    private var signedIn: Bool {
        switch social.state {
        case .ready, .needsProfile: return true
        default: return false
        }
    }

    /// Fetches the overview without a tap once the player is signed in and
    /// has allowed Gemini. Shared per course on the server, so it's usually
    /// already written. A failure leaves the button to try again.
    private func lookUpQuietly(_ profile: CourseProfile) async {
        // Ask again a day after "not found": the server may know more by then.
        let web = store.entry(for: profile.key)?.web
        let due = web.map { $0.overview == nil && $0.fetchedAt < Date().addingTimeInterval(-24 * 3600) } ?? true
        guard due, signedIn,
              GeminiConsent.isGranted(consentVersion), !lookingUp else { return }
        lookingUp = true
        defer { lookingUp = false }
        if let web = try? await CourseOverviewService.lookUp(profile, client: social.client), !Task.isCancelled {
            store.saveWeb(web, for: profile.key)
        }
    }

    private func lookUp() {
        guard let profile, !lookingUp else { return }
        if !GeminiConsent.isGranted(consentVersion) {
            askingConsent = true
            return
        }
        errorMessage = nil
        lookingUp = true
        Task {
            defer { lookingUp = false }
            do {
                let web = try await CourseOverviewService.lookUp(profile, client: social.client)
                store.saveWeb(web, for: profile.key)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
