import SwiftUI

struct MarkdownInstructionsToggle: View {
    @AppStorage(ChatSystemPrompt.markdownInstructionsKey) private var isEnabled = false

    var body: some View {
        Toggle(isOn: $isEnabled) {
            Label {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Markdown Instructions")
//                    Text("Ask models to use Markdown and spoiler tags in every chat.")
//                        .font(.footnote)
//                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "textformat")
            }
        }
        .accessibilityHint("Applies to future replies in all chats.")
        .accessibilityIdentifier("chat.markdown-instructions")
    }
}
