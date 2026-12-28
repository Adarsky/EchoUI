import SwiftUI

/// Fit inline expressions in the original TextKit paragraph. Promote an
/// oversized expression to its own scrollable line at its natural size.
struct ChatMathParagraph: View {
    let text: AttributedString
    let reveal: ChatTextRevealState
    @Environment(\.fontResolutionContext) private var context
    @Environment(\.font) private var font
    @Environment(\.displayScale) private var scale
    @Environment(\.chatUsesSavedMath) private var saved
    @Environment(\.chatRevealedSpoilers) private var revealed

    var body: some View {
        let size = (font ?? .body).resolve(in: context).pointSize
        let widest = text.runs.compactMap { run -> CGFloat? in
            guard let math = run[ChatMathAttribute.self],
                  run[ChatSpoilerAttribute.self].map(revealed.contains) ?? true else { return nil }
            return ChatMathRenderer.width(math, size: size, scale: scale)
        }.max()
        if let widest {
            ViewThatFits(in: .horizontal) {
                paragraph.frame(idealWidth: widest)
                ChatOverflowingMath(text: text, width: widest, size: size, scale: scale, revealed: revealed)
            }
        } else {
            paragraph
        }
    }

    @ViewBuilder private var paragraph: some View {
        if saved, !text.runs.contains(where: { $0.link != nil || $0[ChatSpoilerAttribute.self] != nil }) {
            ChatSavedMathView(text: text).equatable()
        } else {
            ChatMarkdownLinkText(text: text, reveal: reveal).equatable()
        }
    }
}

/// Defer splitting until ViewThatFits actually needs the overflow alternative.
private struct ChatOverflowingMath: View {
    let text: AttributedString
    let width: CGFloat
    let size: CGFloat
    let scale: CGFloat
    let revealed: Set<Int>

    var body: some View {
        ChatMarkdownInlineView(parts: split())
    }

    private func split() -> [ChatMarkdownInline] {
        var parts: [ChatMarkdownInline] = []
        var start = text.startIndex
        for run in text.runs {
            guard let math = run[ChatMathAttribute.self],
                  run[ChatSpoilerAttribute.self].map(revealed.contains) ?? true,
                  ChatMathRenderer.width(math, size: size, scale: scale) == width else { continue }
            if start != run.range.lowerBound {
                parts.append(.init(id: parts.count, text: AttributedString(text[start..<run.range.lowerBound])))
            }
            for _ in text[run.range].characters {
                parts.append(.init(id: parts.count, text: AttributedString(), displayMath: math))
            }
            start = run.range.upperBound
        }
        if start != text.endIndex {
            parts.append(.init(id: parts.count, text: AttributedString(text[start...])))
        }
        return parts
    }
}
