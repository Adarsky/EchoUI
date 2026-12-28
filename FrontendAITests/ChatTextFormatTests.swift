import Foundation
import Testing
@testable import FrontendAI

struct ChatTextFormatTests {
    @Test
    func formatsRenderAndToggleWithOrWithoutTheirMarkers() throws {
        let word = "secret"
        let full = NSRange(location: 0, length: word.utf16.count)
        for format in ChatTextFormat.allCases {
            let edit = try #require(format.edit(in: word, selection: full))
            #expect(!edit.removing)
            #expect((edit.replacement as NSString).substring(with: edit.selection) == word)
            let text = try #require(ChatMarkdownParser.parse(edit.replacement).first?.text)
            #expect(String(text.characters) == word)
            let run = try #require(text.runs.first)
            switch format {
            case .bold: #expect(run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true)
            case .italic: #expect(run.inlinePresentationIntent?.contains(.emphasized) == true)
            case .strikethrough: #expect(run.inlinePresentationIntent?.contains(.strikethrough) == true)
            case .code: #expect(run.inlinePresentationIntent?.contains(.code) == true)
            case .spoiler: #expect(run[ChatSpoilerAttribute.self] == 0)
            }
            let all = NSRange(location: 0, length: edit.replacement.utf16.count)
            for selection in [edit.selection, all] {
                let undo = try #require(format.edit(in: edit.replacement, selection: selection))
                #expect(undo.removing)
                #expect(undo.range == all)
                #expect(undo.replacement == word)
                #expect(undo.selection == full)
            }
        }
    }

    @Test
    func spoilerPreservesOuterWhitespaceAndSelectsTheSameUnicodeText() throws {
        let secret = "🌙 тайна\n\n👩🏽‍🚀 cafe\u{301}"
        let selected = " \t" + secret + " \n"
        let source = "✨" + selected + "end"
        let edit = try #require(ChatTextFormat.spoiler.edit(in: source, selection: (source as NSString).range(of: selected)))
        let result = (source as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
        #expect(result == "✨ \t<spoiler>\(secret)</spoiler> \nend")
        #expect((result as NSString).substring(with: edit.selection) == secret)
        let undo = try #require(ChatTextFormat.spoiler.edit(in: result, selection: edit.selection))
        #expect((result as NSString).replacingCharacters(in: undo.range, with: undo.replacement) == source)
        #expect(undo.selection == (source as NSString).range(of: secret))
    }

    @Test
    func boldAndItalicCanBeAppliedIndependently() throws {
        let original = "**word**"
        let word = (original as NSString).range(of: "word")
        let italic = try #require(ChatTextFormat.italic.edit(in: original, selection: word))
        #expect(!italic.removing)
        let both = (original as NSString).replacingCharacters(in: italic.range, with: italic.replacement)
        #expect(both == "***word***")
        let removeItalic = try #require(ChatTextFormat.italic.edit(in: both, selection: italic.selection))
        #expect((both as NSString).replacingCharacters(in: removeItalic.range, with: removeItalic.replacement) == original)
        let removeBold = try #require(ChatTextFormat.bold.edit(in: both, selection: italic.selection))
        #expect((both as NSString).replacingCharacters(in: removeBold.range, with: removeBold.replacement) == "*word*")
    }

    @Test
    func codeKeepsLiteralBackticks() throws {
        let source = "`name` = value"
        let selection = NSRange(location: 0, length: source.utf16.count)
        let edit = try #require(ChatTextFormat.code.edit(in: source, selection: selection))
        #expect(edit.replacement == "`` `name` = value ``")
        let rendered = try #require(ChatMarkdownParser.parse(edit.replacement).first?.text)
        #expect(String(rendered.characters) == source)
        let undo = try #require(ChatTextFormat.code.edit(in: edit.replacement, selection: edit.selection))
        #expect(undo.replacement == source)
        #expect(undo.removing)
    }

    @Test
    func spoilerWrapsAndUnwrapsTheWholeInlineCodeSpan() throws {
        for (span, value) in [("`secret`", "secret"), ("``a`b``", "a`b"), ("`` `x` = 1 ``", "`x` = 1")] {
            let source = "A \(span) here"
            let selected = (source as NSString).range(of: value)
            let edit = try #require(ChatTextFormat.spoiler.edit(in: source, selection: selected))
            let result = (source as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
            #expect(result == "A <spoiler>\(span)</spoiler> here")

            let rendered = try #require(ChatMarkdownParser.parse(result).first?.text)
            #expect(String(rendered.characters) == "A \(value) here")
            let code = try #require(rendered.runs.first { $0.inlinePresentationIntent?.contains(.code) == true })
            #expect(code[ChatSpoilerAttribute.self] == 2)

            for selection in [edit.selection, (result as NSString).range(of: value)] {
                let undo = try #require(ChatTextFormat.spoiler.edit(in: result, selection: selection))
                #expect(undo.removing)
                #expect((result as NSString).replacingCharacters(in: undo.range, with: undo.replacement) == source)
            }
        }
    }

    @Test
    func keepsAdjacentCodeSpansOutsideTheSelection() throws {
        let source = "`one` and `two`"
        let selection = (source as NSString).range(of: "and")
        let edit = try #require(ChatTextFormat.spoiler.edit(in: source, selection: selection))
        #expect(edit.range == selection)
        #expect(edit.replacement == "<spoiler>and</spoiler>")

        let code = "``name``"
        let value = (code as NSString).range(of: "name")
        let bold = try #require(ChatTextFormat.bold.edit(in: code, selection: value))
        #expect(bold.replacement == "**``name``**")
        let plain = try #require(ChatTextFormat.code.edit(in: code, selection: value))
        #expect(plain.range == NSRange(location: 0, length: code.utf16.count))
        #expect(plain.replacement == "name")
    }

    @Test
    func ignoresMissingInvalidAndBlankSelections() {
        let source = "🌙 \n"
        for range in [NSRange(location: 0, length: 0), NSRange(location: 0, length: 1),
                      NSRange(location: 2, length: 2), NSRange(location: -1, length: 1),
                      NSRange(location: NSNotFound, length: 1), NSRange(location: 1, length: Int.max)] {
            #expect(ChatTextFormat.spoiler.edit(in: source, selection: range) == nil)
        }
    }
}
