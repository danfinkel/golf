import SwiftUI

/// Asks once before anything is sent to Google Gemini: what is sent, who
/// receives it, and what Google may do with it. App Store guideline
/// 5.1.2(i) requires this before personal data goes to a third-party AI.
struct GeminiConsentSheet: View {
    @AppStorage(GeminiConsent.storageKey) private var consentVersion = 0
    @Environment(\.dismiss) private var dismiss
    /// Called with true when the player allows it, false when they don't.
    let onDecision: (Bool) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Gemini answers on Google's servers, not on your iPhone. Before you use it, here is what leaves your phone.")
                        .foregroundStyle(Theme.ink)

                    point("What is sent",
                          "A text summary of the round or session you ask about: scores, stats, club averages, strike and strokes gained, next to your recent averages. Also the questions you type and the coach's earlier answers in that chat. For a course overview, the course's name and its pars and yardages, which the app's server also looks up on Wikipedia and OpenStreetMap.")
                    point("What is not sent",
                          "Your name, your TrackMan login, your phone's location, or your raw shot data. The summary holds golf numbers only.")
                    point("Who receives it",
                          "This app's server (on Supabase) passes it to Google Gemini and counts your questions against a daily limit. It is linked to your Feed account so the limit works.")
                    point("What Google may do with it",
                          "Gemini runs on Google's free tier. Google may keep prompts and answers, have people review them, and use them to improve its products.")

                    Text("You can withdraw this any time in Settings. On this iPhone answers with Apple Intelligence and sends nothing.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding()
            }
            .background(Theme.ground.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    Button {
                        consentVersion = GeminiConsent.currentVersion
                        onDecision(true)
                        dismiss()
                    } label: {
                        Text("Allow and use Gemini").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    Button("Not now") {
                        onDecision(false)
                        dismiss()
                    }
                    .controlSize(.large)
                }
                .padding()
                .background(.bar)
            }
            .navigationTitle("Send to Google Gemini?")
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled()
        .themed()
    }

    private func point(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline).foregroundStyle(Theme.ink)
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
    }
}
