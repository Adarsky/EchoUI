import SwiftUI

struct MarkdownInstructionsToggle: View {
    @AppStorage(ChatSystemPrompt.markdownInstructionsKey) private var isEnabled = false

    var body: some View {
        Toggle(isOn: $isEnabled) {
            Text("Markdown instructions")
            Text("Ask models to use Markdown and spoiler tags in every chat.")
        }
        .accessibilityIdentifier("chat.markdown-instructions")
    }
}
