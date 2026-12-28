import SwiftUI
import Testing
@testable import FrontendAI

@MainActor
struct ChatMathLayoutStressTests {
    // Split openers, closers and commands across packets. Adjacent equal equations
    // can share an attributed run, while emoji occupy several UTF-16 code units.
    private let stanza = [
        "Start ", "🧭 ", "with ", "$", "x", "^", "2", "$", " then ", "$", "\\sqrt", "{", "x", "}", "$", ".", "\n",
        "A ", "ratio ", "\\", "(", "\\frac", "{a}", "{b}", "\\", ")", " in ", "a longer ", "line of ", "text.", "\n",
        "Pair ", "$", "x^2", "$", "$", "x^2", "$", " here ", "👩🏽‍💻", ".", "\n",
        "Root ", "\\", "(", "\\sqrt", "{x}", "\\", ")", " at ", "the end."
    ]

    @Test
    func completedLinesKeepTheirTextKitRectsThroughoutStreaming() throws {
        let tokens = stanza + ["\n"] + stanza + ["\n"] + stanza
        let visible = Array(repeating: """
            Start 🧭 with \u{FFFC} then \u{FFFC}.
            A ratio \u{FFFC} in a longer line of text.
            Pair \u{FFFC}\u{FFFC} here 👩🏽‍💻.
            Root \u{FFFC} at the end.
            """, count: 3).joined(separator: "\n")
        let rates = [[5], [60], [3_000], [3, 60, 500, 9, 3_000, 40, 250]]
        let typeSizes = [DynamicTypeSize.large, .accessibility3]
        // iPhone 17 Pro Max, with the chat stack's 8 pt margin on each side.
        // Full-width messages keep the vertical bubble inset only.
        let rowWidth: CGFloat = 440 - 2 * 8
        let sweep = ProcessInfo.processInfo.environment["CHAT_TEST_ALL_WIDTHS"] == "1"
        let percentages = sweep ? Array(45...100) : [45, 60, 76, 78, 82, 100]
        let widths: [(String, CGFloat)] = percentages.map { percent in
            ("\(percent)% bubble", rowWidth * CGFloat(percent) / 100 - 2 * ChatMessageBubble.contentInset)
        } + [("100% full width", rowWidth), ("narrow", 180), ("standard", 328)]
        var updates = 0
        var checkedRects = 0
        var changedRects = 0
        for (mode, width) in widths {
            let previousUpdates = updates
            let previousChecks = checkedRects
            let previousChanges = changedRects
            for typeSize in typeSizes {
                var environment = EnvironmentValues()
                environment.dynamicTypeSize = typeSize
                environment.displayScale = 3
                for profile in rates {
                    let run = "rates \(profile), \(mode), \(width) pt, \(typeSize)"
                    let changesAtStart = changedRects
                    var previousSize: CGSize?
                    do {
                        let paragraph = makeParagraph()
                        var renderer = ChatMarkdownRenderer()
                        var stable: [Line] = []
                        let prefixes = prefixLengths(count: tokens.count, rates: profile)
                        // Measure the entire last streaming packet, then the same document after finalization.
                        for (step, length) in (prefixes + [tokens.count]).enumerated() {
                            let streaming = step < prefixes.count
                            let source = tokens.prefix(length).joined()
                            let blocks = renderer.render(source, isStreaming: streaming)
                            try #require(blocks.count == 1 && blocks[0].parts.count == 1)
                            let text = ChatMarkdownLinkTextStyle.attributedText(
                                blocks[0].parts[0].text, environment: environment, textColor: .primary
                            )
                            let complete = length == tokens.count
                            try #require(visible.hasPrefix(text.string), "Unexpected raw syntax at token \(length)")
                            if complete {
                                try #require(text.string == visible)
                                try verifyAttachments(text)
                            }
                            paragraph.setText(text, color: .label, revealed: [])
                            let size = paragraph.textSize(width: width)
                            paragraph.frame = CGRect(origin: .zero, size: size)
                            paragraph.layoutIfNeeded()
                            let rects = try completedRects(in: paragraph.textView, complete: complete)
                            let context = "\(run), token \(length), streaming \(streaming)"
                            #expect(rects.count >= stable.count, "Lost a completed line at \(context)")
                            for index in stable.indices where !rects.indices.contains(index) || stable[index] != rects[index] {
                                if changedRects == changesAtStart {
                                    let current = rects.indices.contains(index) ? String(describing: rects[index]) : "missing"
                                    Issue.record("""
                                        Line \(index) moved at \(context)
                                        Before \(String(describing: previousSize)) \(stable[index])
                                        After \(size) \(current)
                                        """)
                                }
                                changedRects += 1
                            }
                            previousSize = size
                            checkedRects += stable.count
                            stable = rects
                            updates += 1
                        }
                        #expect(stable.count >= 12)
                    } catch {
                        Issue.record(error, "Stopped \(run) before completion")
                    }
                    if changedRects > changesAtStart {
                        print("LaTeX TextKit \(run) changed \(changedRects - changesAtStart) completed fragments")
                    }
                }
            }
            let layouts = updates - previousUpdates
            let checks = checkedRects - previousChecks
            #expect(layouts > 200 && checks > layouts)
            let changes = changedRects - previousChanges
            print("LaTeX TextKit \(mode) (\(width) pt): \(layouts) layouts, \(checks) line checks, \(changes) changes")
        }
        let runs = widths.count * typeSizes.count * rates.count
        #expect(changedRects == 0)
        print("LaTeX TextKit stress: \(updates) layouts, \(checkedRects) line checks, \(changedRects) changes across \(runs) runs")
    }

    /// Simulate a 30 Hz delivery clock with integer token credit and no wall-clock waits.
    private func prefixLengths(count: Int, rates: [Int]) -> [Int] {
        var credit = 0
        var lengths: [Int] = []
        while (lengths.last ?? 0) < count {
            credit += rates[lengths.count % rates.count]
            guard credit >= 30 else { continue }
            lengths.append(min(count, (lengths.last ?? 0) + credit / 30))
            credit %= 30
        }
        return lengths
    }

    private func makeParagraph() -> ChatMarkdownParagraphView {
        let paragraph = ChatMarkdownParagraphView()
        let view = paragraph.textView
        view.isEditable = false
        view.isSelectable = true
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.adjustsFontForContentSizeCategory = false
        view.dataDetectorTypes = []
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return paragraph
    }

    private func verifyAttachments(_ text: NSAttributedString) throws {
        let offsets = text.string.utf16.enumerated().filter { $0.element == 0xFFFC }.map(\.offset)
        try #require(offsets.count == 18)
        for offset in offsets {
            let attachment = try #require(text.attribute(.attachment, at: offset, effectiveRange: nil) as? NSTextAttachment)
            let image = try #require(attachment.image)
            #expect(image.size.width > 0 && image.size.height > 0)
        }
    }

    private struct Line: Equatable {
        let text: String
        let baseline: CGPoint
        let positions: [CGPoint]
    }

    /// Compare the actual rendered glyph origins. A selection rectangle can
    /// include a trailing space when a line wraps, even if no glyph moved.
    private func completedRects(in view: UITextView, complete: Bool) throws -> [Line] {
        let layout = try #require(view.textLayoutManager)
        layout.ensureLayout(for: layout.documentRange)
        var lines: [Line] = []
        layout.enumerateTextLayoutFragments(from: nil, options: []) { fragment in
            for line in fragment.textLineFragments where line.characterRange.length > 0 {
                let characters = (line.attributedString.string as NSString).substring(with: line.characterRange)
                let text = characters.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                let origin = CGPoint(x: fragment.layoutFragmentFrame.minX + line.typographicBounds.minX + line.glyphOrigin.x,
                                     y: fragment.layoutFragmentFrame.minY + line.typographicBounds.minY + line.glyphOrigin.y)
                let locations = text.indices.map { index in
                    line.locationForCharacter(at: line.characterRange.location + index.utf16Offset(in: text))
                }
                lines.append(Line(text: text, baseline: origin, positions: locations))
            }
            return true
        }
        try #require(!lines.isEmpty)
        if !complete, !view.attributedText.string.hasSuffix("\n") { lines.removeLast() }
        return lines
    }
}
