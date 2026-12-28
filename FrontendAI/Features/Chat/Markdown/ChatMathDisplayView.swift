import SwiftUI

/// Only a formula wider than its container needs a horizontal scroll view.
struct ChatMathDisplayView: View {
    let expression: ChatMathExpression
    var expands = true
    @Environment(\.chatClipboard) private var clipboard
    @Environment(\.chatMarkdownTextColor) private var textColor
    @Environment(\.displayScale) private var scale
    @Environment(\.fontResolutionContext) private var context
    @Environment(\.font) private var font

    var body: some View {
        let id = expression.isDisplay ? "chat.math.display" : "chat.math.inline"
        let content = formula
        ViewThatFits(in: .horizontal) {
            content.fixedSize()
            ScrollView(.horizontal) {
                content
                    .padding(.bottom, 5)
                    .accessibilityIdentifier(id + "-image")
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(id + "-scroll")
        }
        .frame(maxWidth: expands ? .infinity : nil)
        .contextMenu {
            Button("Copy LaTeX", systemImage: "doc.on.doc") {
                clipboard.copy(expression.source)
            }
        }
    }

    @ViewBuilder private var formula: some View {
        let size = (font ?? .body).resolve(in: context).pointSize
        if let result = ChatMathRenderer.render(expression, size: size, color: .black, scale: scale) {
            Image(uiImage: result.image)
                .renderingMode(.template)
                .foregroundStyle(textColor)
                .accessibilityLabel(expression.source)
        } else {
            Text(verbatim: expression.source)
                .monospaced()
        }
    }
}
