enum ChatSystemPrompt {
    static let markdownInstructionsKey = "chatMarkdownInstructionsEnabled"

    private static let markdownInstructions = """
    Use Markdown in your replies. Write *actions* in italics, highlight **key details** in bold, and wrap spoilers in <spoiler>hidden text</spoiler>. Use headings, lists, checklists, quotes, tables, links, images, dividers, ~~strikethrough~~, and inline or fenced code where they fit.
    """

    static func make(persona: String?, character: String, includeMarkdownInstructions: Bool,
                     scenario: String? = nil) -> String {
        [
            CharacterTextFormatting.normalized(persona ?? ""),
            CharacterTextFormatting.normalized(character),
            CharacterTextFormatting.normalized(scenario ?? ""),
            includeMarkdownInstructions ? markdownInstructions : ""
        ]
        .filter { !$0.isEmpty }
        .joined(separator: "\n\n")
    }
}
