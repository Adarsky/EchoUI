import SwiftUI
import Testing
import UIKit
@testable import FrontendAI

@MainActor
struct ChatMathWidthIntegrationTests {
    @Test(arguments: [45, 76, 78])
    func completedTextStaysInPlaceInStreamingBubble(percent: Int) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        var appearance = ChatAppearanceSnapshot.defaultValue
        appearance.botMessageBubbleWidthRatio = Double(percent) / 100
        let width = CGFloat(440 - 2 * 8) * CGFloat(appearance.clampedBotMessageBubbleWidthRatio)
        // Match the word boundaries that exposed reflow in ChatMathLayoutStressTests.
        let source = #"Start 🧭 with $x^2$ then $\sqrt{x}$."# + "\n" + #"A ratio \(\frac{a}{b}\)"#
        let message = ChatMessageModel(content: source, isUser: false)
        message.setStreaming(true)
        let host = UIHostingController(rootView:
            ChatMessageBubble(message: message)
                .environment(\.chatAppearance, appearance)
                .dynamicTypeSize(.accessibility3)
                .frame(width: width, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        )
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        window.layoutIfNeeded()
        host.view.layoutIfNeeded()

        let sentence = " in a longer line of text."
        let prefix: String
        let target: String
        let suffix: String
        let next: String
        switch percent {
        case 45:
            (prefix, target, suffix, next) = (" in ", "\u{fffc}", " in", "a longer ")
        case 76:
            (prefix, target, suffix, next) = (sentence, "text.", "text.", "\nPair ")
        default:
            let pair = "\nPair $x^2$$x^2$ here 👩🏽‍💻."
            (prefix, target, suffix, next) = (sentence + pair, "👩🏽‍💻", "👩🏽‍💻.", "\nRoot ")
        }
        message.appendChunk(prefix, to: 0)
        let before = try await measure(target, in: host.view, suffix: suffix)
        message.appendChunk(next, to: 0)
        let after = try await measure(target, in: host.view, suffix: next.trimmingCharacters(in: .whitespacesAndNewlines))
        print("\(percent)% bubble, accessibility3, \(target) before \(before) after \(after)")
        #expect(before.line == after.line)
        #expect(before.position == after.position)
    }

    private func measure(_ target: String, in root: UIView, suffix: String) async throws -> (line: Int, position: CGPoint) {
        func find(_ view: UIView) -> ChatMarkdownTextView? {
            if let text = view as? ChatMarkdownTextView,
               text.text.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix(suffix) { return text }
            for child in view.subviews {
                if let match = find(child) { return match }
            }
            return nil
        }

        for _ in 0..<50 where find(root) == nil {
            try await Task.sleep(for: .milliseconds(10))
            root.layoutIfNeeded()
        }
        let text = try #require(find(root))
        text.layoutIfNeeded()
        if target == "👩🏽‍💻" {
            try #require(text.text.contains("Pair \u{fffc}\u{fffc} here"))
        }
        if target == "\u{fffc}" {
            let last = (text.attributedText.string as NSString).range(of: target, options: .backwards)
            try #require(last.location != NSNotFound)
            let source = text.attributedText.attribute(.chatMathSource, at: last.location, effectiveRange: nil) as? String
            try #require(source == #"\frac{a}{b}"#)
        }
        let font = try #require(text.attributedText.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
        #expect(font.pointSize > 25)
        let layout = try #require(text.textLayoutManager)
        layout.ensureLayout(for: layout.documentRange)
        var result: (line: Int, position: CGPoint)?
        layout.enumerateTextLayoutFragments(from: nil, options: []) { fragment in
            for (index, line) in fragment.textLineFragments.enumerated() {
                let string = line.attributedString.string as NSString
                let range = string.range(of: target, options: .backwards, range: line.characterRange)
                guard range.location != NSNotFound else { continue }
                let origin = line.locationForCharacter(at: range.location)
                result = (index, CGPoint(x: fragment.layoutFragmentFrame.minX + line.typographicBounds.minX + origin.x,
                                         y: fragment.layoutFragmentFrame.minY + line.typographicBounds.minY + line.glyphOrigin.y))
            }
            return true
        }
        return try #require(result)
    }
}
