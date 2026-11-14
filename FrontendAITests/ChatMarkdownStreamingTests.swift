import Foundation
import Testing
@testable import FrontendAI

struct ChatMarkdownStreamingTests {
    @Test(arguments: ["*hello", "_hello", "**hello", "__hello", "***hello", "___hello", "~~hello", "`hello"])
    func openInlineSyntaxIsAlreadyFormatted(_ source: String) {
        var renderer = ChatMarkdownRenderer()
        let text = renderer.render(source, isStreaming: true).first?.parts.first?.text
        #expect(text.map { String($0.characters) } == "hello")
        let intent = text?.runs.first?.inlinePresentationIntent
        if source.hasPrefix("***") || source.hasPrefix("___") {
            #expect(intent?.contains([.stronglyEmphasized, .emphasized]) == true)
        } else if source.hasPrefix("**") || source.hasPrefix("__") {
            #expect(intent?.contains(.stronglyEmphasized) == true)
        } else if source.hasPrefix("~~") {
            #expect(intent?.contains(.strikethrough) == true)
        } else if source.hasPrefix("`") {
            #expect(intent?.contains(.code) == true)
        } else {
            #expect(intent?.contains(.emphasized) == true)
        }
    }

    @Test(arguments: [
        "*hello*", "**hello**", "***hello***", "~~hello~~", "`hello`",
        "**bold and *italic***", "*italic and **bold***", "word_with_underscores",
        "\\*literal", "`literal * and _`", "``literal ` and *``", "---", "***", "___",
        "```swift\nlet pattern = \"*unfinished\"", "~~~\n*unfinished",
        "- ```swift\n  let pattern = \"*unfinished\"",
        "[a link](https://example.com/a_b)", "[a link](https://example.com/a_(b))",
        "[a link](https://example.com \"title (with punctuation\")",
        "<https://example.com/a*b>", "[id]: https://example.com/a*b", "<span title=\"*\">text</span>",
        "# Heading\n\nParagraph", "    *indented code", "> ```\n> *code"
    ])
    func completeSyntaxAndLiteralContextsStayUnchanged(_ source: String) {
        #expect(ChatMarkdownStreamingSource.completing(source) == source)
    }

    @Test
    func streamingCompletesNestedStylesAndPartialLinks() {
        for source in ["*hello ", "**hello ", "***hello**", "**bold *hello", "*[hello](https://exam"] {
            let completed = ChatMarkdownStreamingSource.completing(source)
            let text = ChatMarkdownParser.parse(completed).first?.parts.first?.text
            #expect(text?.runs.contains { $0.inlinePresentationIntent?.contains(.emphasized) == true
                || $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true } == true)
            #expect(text.map { !String($0.characters).contains("*") } == true)
        }
        #expect(ChatMarkdownStreamingSource.completing("[hello](https://exam") == "hello")
        #expect(ChatMarkdownStreamingSource.completing("[hello") == "hello")
        #expect(ChatMarkdownStreamingSource.completing("word *") == "word ")
        #expect(ChatMarkdownStreamingSource.completing("word `") == "word ")
        #expect(ChatMarkdownStreamingSource.completing("``code`") == "``code``")
    }

    @Test
    func streamCompletionRestoresExactMarkdownWithoutChangingSource() {
        var renderer = ChatMarkdownRenderer()
        let source = "*unfinished"
        _ = renderer.render(source, isStreaming: true)
        #expect(renderer.render(source) == ChatMarkdownParser.parse(source))
        #expect(renderer.parseCount == 2)
        _ = renderer.render(source)
        #expect(renderer.parseCount == 2)
    }

    @Test
    func streamingCacheMatchesFreshProvisionalParsing() {
        let document = "# Heading\n\nFirst *italic*.\n\nSecond **bold**.\n\n> ***Both***\n\n[link](https://example.com)\n\n`code`\n\nEnd"
        var source = ""
        var renderer = ChatMarkdownRenderer()
        for character in document {
            source.append(character)
            let actual = renderer.render(source, isStreaming: true)
            var fresh = ChatMarkdownRenderer()
            #expect(actual == fresh.render(source, isStreaming: true), "\(source.debugDescription)")
        }
        #expect(renderer.render(document) == ChatMarkdownParser.parse(document))
    }

    @Test @MainActor
    func modelUsesProvisionalSyntaxOnlyWhileStreaming() {
        let message = ChatMessageModel(content: "*already italic", isUser: false)
        message.setStreaming(true)
        #expect(message.markdownBlocks[0].parts[0].text.runs.first?.inlinePresentationIntent?.contains(.emphasized) == true)
        #expect(message.content == "*already italic")
        message.setStreaming(false)
        #expect(String(message.markdownBlocks[0].parts[0].text.characters) == "*already italic")
    }

    @Test(arguments: ["[", "<"])
    func adversarialUnclosedDelimitersHaveBoundedWork(_ delimiter: String) {
        let source = String(repeating: delimiter, count: 16_000)
        // Previously '[' recursed 16,000 times and crashed the process; '<' repeatedly
        // searched the remaining suffix. Budget exhaustion preserves exact input.
        #expect(ChatMarkdownStreamingSource.completing(source) == source)
        var renderer = ChatMarkdownRenderer()
        #expect(!renderer.render(source, isStreaming: true).isEmpty)
    }

    @Test
    func oversizedProvisionalTailKeepsExactSource() {
        let source = "*" + String(repeating: "text ", count: 60_000)
        #expect(ChatMarkdownStreamingSource.completing(source) == source)
    }
}
