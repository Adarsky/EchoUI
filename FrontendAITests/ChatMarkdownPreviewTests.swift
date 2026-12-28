import Foundation
import Testing
@testable import FrontendAI

struct ChatMarkdownPreviewTests {
    @Test
    func keepsEmphasisAndEscapedStars() {
        let preview = ChatMarkdownPreview.render(#"**Bold**\* and *italic* with `code`"#)
        #expect(String(preview.characters) == "Bold* and italic with code")
        let styles = preview.runs.compactMap(\.inlinePresentationIntent)
        #expect(styles.contains(.stronglyEmphasized))
        #expect(styles.contains(.emphasized))
        #expect(styles.contains(.code))
    }

    @Test
    func longBoldPassageIsStillFormattedAtPreviewBoundary() {
        let preview = ChatMarkdownPreview.render("**" + String(repeating: "word ", count: 300) + "**")
        #expect(preview.runs.first?.inlinePresentationIntent == .stronglyEmphasized)
        #expect(!preview.characters.contains("*"))
    }

    @Test
    func listRowsHaveNoInteractiveLinksOrVisibleSpoilers() {
        let preview = ChatMarkdownPreview.render("# See [more](https://example.invalid)\n\n<spoiler>**private** text</spoiler>")
        #expect(String(preview.characters) == "See more …")
        #expect(preview.runs.allSatisfy { $0.link == nil && $0.imageURL == nil })
        #expect(String(ChatMarkdownPreview.render("  ", fallback: "Empty").characters) == "Empty")
    }
}
