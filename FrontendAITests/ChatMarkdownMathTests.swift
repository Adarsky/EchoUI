import Foundation
import Testing
@testable import FrontendAI

struct ChatMarkdownMathTests {
    @Test
    func inlineMathKeepsOneCharacterPerFormulaAndSurroundingFormatting() throws {
        let source = #"🌙 **\(\sqrt{x_i} + y^2\)** and $a*b_c$."#
        let text = try #require(ChatMarkdownParser.parse(source).first?.parts.first?.text)
        #expect(String(text.characters) == "🌙 \u{FFFC} and \u{FFFC}.")
        let math = text.runs.filter { $0[ChatMathAttribute.self] != nil }
        #expect(math.compactMap { $0[ChatMathAttribute.self] } == [
            ChatMathExpression(source: #"\sqrt{x_i} + y^2"#, isDisplay: false),
            ChatMathExpression(source: "a*b_c", isDisplay: false)
        ])
        #expect(math.first?.inlinePresentationIntent?.contains(.stronglyEmphasized) == true)
    }

    @Test
    func displayPartsReplaceLineBreaksAndPreserveByteOffsetsAndSpoilers() throws {
        let prefix = "日本語 🌙\n$$\n\\frac{a}{b}\n$$\nafter\n\n"
        let source = prefix + #"<spoiler>\[z_i\]</spoiler>"#
        let blocks = ChatMarkdownParser.parse(source)
        let first = try #require(blocks.first)
        #expect(first.sourceEnd == prefix.utf8.count - 1)
        #expect(first.parts.map { String($0.text.characters) } == ["日本語 🌙", "\u{FFFC}", "after"])
        #expect(first.parts.compactMap(\.displayMath) == [ChatMathExpression(source: #"\frac{a}{b}"#, isDisplay: true)])
        let last = try #require(blocks.last?.parts.first)
        #expect(last.displayMath == ChatMathExpression(source: "z_i", isDisplay: true))
        #expect(last.spoilerID == prefix.utf8.count)
        #expect(blocks.last?.sourceEnd == source.utf8.count)
    }

    @Test
    func adjacentEqualDisplaysKeepBothParts() throws {
        let block = try #require(ChatMarkdownParser.parse("$$x$$$$x$$").first)
        #expect(block.parts.compactMap { $0.displayMath?.source } == ["x", "x"])
    }

    @Test
    func pricesEscapesCodeAndDestinationsStayLiteral() throws {
        let source = #"""
        $5 and $10.90, \$x\$ and `\(x\)`. [site](https://example.com/a$b$c) $x$.

        ```tex
        $$x$$
        \[y\]
        ```

            $z$
        """#
        let blocks = ChatMarkdownParser.parse(source)
        let text = try #require(blocks.first?.parts.first?.text)
        #expect(String(text.characters) == "$5 and $10.90, $x$ and \\(x\\). site \u{FFFC}.")
        #expect(text.runs.compactMap { $0.link?.absoluteString } == ["https://example.com/a$b$c"])
        #expect(blocks.dropFirst().map { String($0.text.characters) } == ["$$x$$\n\\[y\\]\n", "$z$\n"])
    }

    @Test(arguments: [#"\(f(x) = \sqrt[3]{x_i}\)"#, #"\[u = \frac{v}{w}\]"#, "$x_{i+1}$", "$2 + 2$", "$$\na+b\n$$"])
    func incompleteMathDoesNotExposeIntermediateSyntax(_ expression: String) throws {
        var renderer = ChatMarkdownRenderer()
        var source = "Visible "
        for character in expression.dropLast() {
            source.append(character)
            let block = try #require(renderer.render(source, isStreaming: true).first)
            #expect(String(block.text.characters) == "Visible")
        }
        let stopped = try #require(renderer.render(source).first)
        #expect(String(stopped.text.characters) == source.trimmingCharacters(in: .whitespacesAndNewlines))
        let completed = renderer.render("Visible " + expression, isStreaming: true)
        #expect(completed.first?.text.runs.compactMap { $0[ChatMathAttribute.self] }.count == 1)
        #expect(completed == ChatMarkdownParser.parse("Visible " + expression))
    }

    @Test
    func streamedCharactersMatchFreshParsingAcrossRetainedContainers() {
        let source = #"""
        🌔 **$x$**

        > \(y\)

        $$
        \begin{aligned}
        a &= b + 1 \\
        c &= x_i^2
        \end{aligned}
        $$

        <spoiler>

        \[1\]

        \(x_i\)

        $a$

        </spoiler>

        End
        """#
        var renderer = ChatMarkdownRenderer()
        var prefix = ""
        for character in source {
            prefix.append(character)
            var fresh = ChatMarkdownRenderer()
            let actual = renderer.render(prefix, isStreaming: true)
            #expect(actual == fresh.render(prefix, isStreaming: true), "\(prefix.debugDescription)")
        }
        #expect(renderer.render(source) == ChatMarkdownParser.parse(source))
    }

    @Test
    func streamedMathStressOnlyReparsesTheMutableTail() {
        let paragraph = "🌙 \\(x_i\\) **$y$**\n\n$$\n\\frac{a}{b}\n$$\n\n"
        var source = String(repeating: paragraph, count: 150)
        var renderer = ChatMarkdownRenderer()
        let initial = renderer.render(source, isStreaming: true)
        let previousWork = renderer.parsedByteCount
        let extra = String(repeating: paragraph, count: 12)
        for character in extra {
            source.append(character)
            _ = renderer.render(source, isStreaming: true)
        }
        #expect(renderer.blocks.prefix(initial.count).elementsEqual(initial))
        #expect(renderer.parsedByteCount - previousWork < extra.count * paragraph.utf8.count * 2)
        #expect(renderer.blocks == ChatMarkdownParser.parse(source))
    }
}
