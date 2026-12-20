import SwiftUI
import TrackManKit
import WebKit

/// A short description of the round's course, above the round summary.
/// Written from the scorecard (pars, lengths, stroke index) by code, then
/// reworded on the phone with Apple Intelligence where it's available. Each
/// course is written once and saved, so every round there shows the same
/// text. The player can also have Gemini look the course up on the web,
/// once per course; that overview is shown as Google returned it, with its
/// sources and search suggestions.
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
                .task(id: profile.key) { await load(profile) }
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
            webSection(profile)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder private func webSection(_ profile: CourseProfile) -> some View {
        if let web = entry?.web {
            Divider().padding(.vertical, 4)
            Label("From the web · Gemini with Google Search", systemImage: "globe")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            if let overview = web.overview {
                Text(overview)
                    .font(.subheadline)
                    .foregroundStyle(Theme.ink)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Gemini couldn't find this course on the web.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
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
            if let html = web.searchSuggestionsHTML, !html.isEmpty {
                SearchSuggestionsView(html: html)
                    .frame(height: 64)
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
                    Label("Look it up on the web with Gemini", systemImage: "globe")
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

/// Google's search suggestion chips, shown as Google sends them. A tap
/// opens the Google search in Safari rather than inside the app.
private struct SearchSuggestionsView: UIViewRepresentable {
    let html: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        view.scrollView.isScrollEnabled = true
        view.scrollView.bounces = false
        view.accessibilityLabel = "Google search suggestions"
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        guard context.coordinator.loaded != html else { return }
        context.coordinator.loaded = html
        let page = """
        <!DOCTYPE html><html><head><meta name="viewport" content="width=device-width, initial-scale=1">
        <style>body{margin:0;background:transparent;}</style></head><body>\(html)</body></html>
        """
        view.loadHTMLString(page, baseURL: nil)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var loaded: String?

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            // The page itself loads; a tapped chip opens in Safari.
            if action.navigationType == .other && action.targetFrame?.isMainFrame == true {
                return .allow
            }
            if let url = action.request.url, url.scheme == "https" {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
            return .cancel
        }
    }
}
