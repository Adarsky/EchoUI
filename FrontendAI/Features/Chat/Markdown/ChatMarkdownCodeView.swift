import SwiftUI

struct ChatMarkdownCodeView: View {
    let code: AttributedString
    let language: String?
    @Environment(\.chatRevealedSpoilers) private var revealedSpoilers
    @Environment(\.chatClipboard) private var clipboard

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if let language, !language.isEmpty {
                    Text(language).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button("Copy code", systemImage: "doc.on.doc", action: copyCode)
                    .labelStyle(.iconOnly)
                    .font(.caption)
                    .buttonStyle(.borderless)
                    .disabled(code.runs.contains { run in
                        guard let id = run[ChatSpoilerAttribute.self] else { return false }
                        return !revealedSpoilers.contains(id)
                    })
                    .accessibilityIdentifier("markdown.copy-code")
            }
            ScrollView(.horizontal) {
                ChatMarkdownInlineText(text: code)
                    .font(.system(.body, design: .monospaced))
                    .fixedSize(horizontal: true, vertical: true)
                    .textSelection(.enabled)
            }
        }
        .padding(10)
        .background(.primary.opacity(0.06), in: .rect(cornerRadius: 8))
    }

    private func copyCode() {
        clipboard.copy(String(code.characters))
    }
}
