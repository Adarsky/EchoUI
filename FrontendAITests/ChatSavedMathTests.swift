import SwiftUI
import Testing
@testable import FrontendAI

@MainActor
struct ChatSavedMathTests {
    @Test(arguments: [DynamicTypeSize.large, .accessibility3])
    func savedInlineMathFitsAndCopiesAcrossWidthChanges(size: DynamicTypeSize) throws {
        let source = #"🧭 A ratio $\frac{a}{b}$ and a power $x^2$."#
        let text = try #require(ChatMarkdownParser.parse(source).first?.parts.first?.text)
        var environment = EnvironmentValues()
        environment.dynamicTypeSize = size
        environment.displayScale = 3
        let native = ChatMarkdownLinkTextStyle.attributedText(text, environment: environment, textColor: .primary)
        let paragraph = ChatSavedMathView.Paragraph()
        paragraph.setText(native)
        #expect(paragraph.accessibilityLabel == source)
        #expect(paragraph.selection == nil)
        let offsets = native.string.utf16.enumerated().filter { $0.element == 0xFFFC }.map(\.offset)
        try #require(offsets.count == 2)

        for width in [CGFloat(166.8), 400, 166.8] {
            let measured = paragraph.measure(width)
            #expect(measured.width <= width + 1)
            paragraph.frame = CGRect(origin: .zero, size: measured)
            paragraph.layoutIfNeeded()
            paragraph.activateSelection()
            let view = try #require(paragraph.selection)
            view.layoutIfNeeded()
            try #require(view.textLayoutManager == nil)
            let layout = view.layoutManager
            layout.ensureLayout(for: view.textContainer)
            #expect(paragraph.measure(width) == measured)
            for offset in offsets {
                let range = NSRange(location: offset, length: 1)
                let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
                let rect = layout.boundingRect(forGlyphRange: glyphs, in: view.textContainer)
                #expect(!rect.isEmpty)
                #expect(view.bounds.insetBy(dx: -1, dy: -1).contains(rect))
            }
            view.selectedRange = NSRange(location: offsets[0], length: 1)
            #expect(view.selectionWithMathSource() == #"$\frac{a}{b}$"#)
            view.selectedRange = NSRange(location: 0, length: native.length)
            #expect(view.selectionWithMathSource() == source)
        }
    }

    @Test
    func concealedFormulaKeepsItsSizeWithoutExposingTheOriginal() throws {
        let source = #"See <spoiler>$x^2$</spoiler>"#
        let text = try #require(ChatMarkdownParser.parse(source).first?.parts.first?.text)
        let native = ChatMarkdownLinkTextStyle.attributedText(text, environment: .init(), textColor: .primary)
        let paragraph = ChatMarkdownParagraphView()
        let offset = native.length - 1
        let original = try #require(native.attribute(.attachment, at: offset, effectiveRange: nil) as? ChatMathAttachment)
        paragraph.setText(native, color: .label, revealed: [])
        let view = paragraph.textView
        let hidden = try #require(view.attributedText.attribute(.attachment, at: offset, effectiveRange: nil) as? ChatMathAttachment)
        #expect(hidden.bounds == original.bounds)
        #expect(hidden.image == nil)
        #expect(view.attributedText.attribute(.chatMathSource, at: offset, effectiveRange: nil) == nil)
        let id = try #require(native.attribute(.chatSpoilerID, at: offset, effectiveRange: nil) as? Int)
        paragraph.setRevealed([id])
        #expect(view.attributedText.chatTextWithMathSource == "See $x^2$")
        #expect(original.image != nil)
    }
}
