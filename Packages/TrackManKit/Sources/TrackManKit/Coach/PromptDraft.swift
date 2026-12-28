import Foundation

/// A prompt to copy into any AI app: something to ask, then the numbers to
/// answer it from. The golfer picks what to ask and can edit all of it.
/// Any page can offer one by bringing its own templates and data.
public struct PromptDraft: Sendable, Equatable, Identifiable {
    /// One thing to ask about the data.
    public struct Template: Sendable, Equatable, Identifiable {
        public let id: String
        /// Short enough for a segmented picker.
        public let title: String
        /// What the prompt opens with.
        public let request: String

        public init(id: String, title: String, request: String) {
            self.id = id
            self.title = title
            self.request = request
        }
    }

    public let id: String
    /// Never empty; the first one shows first.
    public let templates: [Template]
    /// The numbers, the same under every template.
    public let data: String

    public init(id: String, templates: [Template], data: String) {
        precondition(!templates.isEmpty, "A prompt needs something to ask")
        self.id = id
        self.templates = templates
        self.data = data
    }

    public func text(_ template: Template) -> String { template.request + "\n\n" + data }
}
