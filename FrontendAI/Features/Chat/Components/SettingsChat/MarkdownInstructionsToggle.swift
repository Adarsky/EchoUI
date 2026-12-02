import SwiftUI

struct MarkdownInstructionsToggle: View {
    @AppStorage(ChatSystemPrompt.markdownInstructionsKey) private var isEnabled = false

    var body: some View {
        Toggle(isOn: $isEnabled) {
            Label("Markdown in All Chats", systemImage: "textformat")
        }
        .accessibilityHint("Ask models to use Markdown and spoiler tags in their replies.")
        .accessibilityIdentifier("chat.markdown-instructions")
    }
}
