import Foundation
import Testing
@testable import FrontendAI

struct ChatMarkdownSpoilerTests {
    @Test
    func inlineSpoilersKeepFormattingAndHaveIndependentIDs() throws {
        let prefix = "A 🌙 "
        let first = "<spoiler>red **fox**</spoiler>"
        let between = " and "
        let source = prefix + first + between + "<spoiler>[owl](https://example.com)</spoiler>."
        let paragraph = try #require(ChatMarkdownParser.parse(source).first?.parts.first?.text)
        #expect(String(paragraph.characters) == "A 🌙 red fox and owl.")
        let runs = Array(paragraph.runs)
        #expect(runs.map { $0[ChatSpoilerAttribute.self] } ==
                [nil, prefix.utf8.count, prefix.utf8.count, nil, (prefix + first + between).utf8.count, nil])
        #expect(runs[2].inlinePresentationIntent?.contains(.stronglyEmphasized) == true)
        #expect(runs[4].link?.host == "example.com")
    }

    @Test
    func streamsSplitTagsWithoutDisplayingMarkersOrHiddenTextAsPlainText() throws {
        var renderer = ChatMarkdownRenderer()
        var source = "Visible "
        for chunk in ["<", "sp", "oil", "er>"] {
            source += chunk
            let text = try #require(renderer.render(source, isStreaming: true).first?.text)
            #expect(String(text.characters).trimmingCharacters(in: .whitespaces) == "Visible")
        }
        source += "secret"
        for chunk in ["", "<", "/", "spoil", "er", ">"] {
            source += chunk
            let text = try #require(renderer.render(source, isStreaming: true).first?.text)
            #expect(String(text.characters) == "Visible secret")
            #expect(text.runs.last?[ChatSpoilerAttribute.self] == 8)
        }
        source += " Public"
        let finished = try #require(renderer.render(source).first?.text)
        #expect(finished.runs.last?[ChatSpoilerAttribute.self] == nil)
        #expect(String(finished.characters) == "Visible secret Public")
    }

    @Test
    func crossingBlocksKeepsTheOriginalIDWhenOnlyTheTailIsReparsed() throws {
        let prefix = "Intro\n\n"
        let first = prefix + "<spoiler>\n\n" + (1...40).map { "Hidden \($0)\n\n" }.joined()
        let suffix = "```swift\nlet result = 42\n```\n\n</spoiler>\n\nPublic."
        var renderer = ChatMarkdownRenderer()
        _ = renderer.render(first, isStreaming: true)
        let previousWork = renderer.parsedByteCount
        let result = renderer.render(first + suffix, isStreaming: true)
        #expect(renderer.parsedByteCount - previousWork < 120)
        #expect(result == ChatMarkdownParser.parse(first + suffix))
        #expect(result.dropFirst().dropLast().allSatisfy { block in
            block.text.runs.allSatisfy { $0[ChatSpoilerAttribute.self] == prefix.utf8.count }
        })
        #expect(result[result.count - 2].kind == .codeBlock(languageHint: "swift"))
        #expect(result.last?.text.runs.first?[ChatSpoilerAttribute.self] == nil)
    }

    @Test
    func delimiterLinesKeepTheTextAndItsNativeLineBreaks() throws {
        let source = "<spoiler>\none\ntwo\n</spoiler>"
        let text = try #require(ChatMarkdownParser.parse(source).first?.parts.first?.text)
        #expect(String(text.characters) == "one\ntwo")
        #expect(text.runs.allSatisfy { $0[ChatSpoilerAttribute.self] == 0 })
    }

    @Test
    func tagsInLiteralContextsStayLiteralAndImagesKeepTheirSpoilerID() throws {
        let source = """
        \\<spoiler>escaped\\</spoiler>, `<spoiler>` and &lt;spoiler&gt;

        ```xml
        <spoiler>
        literal
        </spoiler>
        ```

        <spoiler>![](https://example.com/hidden.png)</spoiler>
        """
        let blocks = ChatMarkdownParser.parse(source)
        #expect(String(blocks[0].text.characters) == "<spoiler>escaped</spoiler>, <spoiler> and <spoiler>")
        #expect(String(blocks[1].text.characters) == "<spoiler>\nliteral\n</spoiler>\n")
        #expect(blocks.prefix(2).allSatisfy { $0.text.runs.allSatisfy { $0[ChatSpoilerAttribute.self] == nil } })
        let picture = try #require(blocks[2].parts.first)
        #expect(picture.text.characters.isEmpty)
        #expect(picture.imageURL?.lastPathComponent == "hidden.png")
        #expect(picture.spoilerID != nil)
    }
}
