import SwiftUI

/// Pages and contact details the App Store requires inside the app: the
/// privacy policy (guideline 5.1.1) and a way to reach us (guideline 1.2).
enum AppLinks {
    static let supportEmail = "dan.finkel@gmail.com"
    static let privacyPolicy = URL(string: "https://github.com/danfinkel/golf/blob/main/docs/privacy-policy.md")!
    static let communityRules = URL(string: "https://github.com/danfinkel/golf/blob/main/docs/community-rules.md")!
    static let terms = URL(string: "https://github.com/danfinkel/golf/blob/main/docs/terms.md")!
    static let support = URL(string: "https://github.com/danfinkel/golf/blob/main/docs/support.md")!
    static let email = URL(string: "mailto:\(supportEmail)")!
}

/// The Settings section with the privacy policy, the Feed's rules and how to
/// get in touch.
struct AboutSection: View {
    var body: some View {
        Section {
            Link(destination: AppLinks.privacyPolicy) { Label("Privacy policy", systemImage: "hand.raised") }
            Link(destination: AppLinks.terms) { Label("Terms", systemImage: "doc.text") }
            Link(destination: AppLinks.communityRules) { Label("Feed rules", systemImage: "person.2") }
            Link(destination: AppLinks.support) { Label("Help and support", systemImage: "questionmark.circle") }
            Link(destination: AppLinks.email) { Label("Email us", systemImage: "envelope") }
        } header: {
            Text("About")
        } footer: {
            Text("Questions, problems or something to report: \(AppLinks.supportEmail). D-Plane isn't affiliated with TrackMan.")
        }
    }
}
