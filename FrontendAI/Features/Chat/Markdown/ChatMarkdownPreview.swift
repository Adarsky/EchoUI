import Foundation

/// A short, non-interactive line. Only the surrounding list row can receive taps.
enum ChatMarkdownPreview {
    static func render(_ source: String, fallback: String = "") -> AttributedString {
        let prefix = source.prefix(1024)
        let input = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return AttributedString(fallback) }
        guard input.contains(where: { "*_~`[]<>#$\\\n\r".contains($0) }) else {
            return AttributedString(input)
        }

        var result = AttributedString()
        var hiddenID: Int?
        func append(_ block: ChatMarkdownBlock) {
            if !block.text.characters.isEmpty, !result.characters.isEmpty {
                result.append(AttributedString(" "))
            }
            for run in block.text.runs {
                if let id = run[ChatSpoilerAttribute.self] {
                    if id != hiddenID { result.append(AttributedString("…")) }
                    hiddenID = id
                    continue
                }
                let characters = block.text[run.range].characters
                let text = run[ChatMathAttribute.self].map { String(repeating: $0.source, count: characters.count) }
                    ?? String(characters)
                var part = AttributedString(text.replacingOccurrences(of: "\n", with: " ")
                    .replacingOccurrences(of: "\r", with: " "))
                var style = run.inlinePresentationIntent ?? []
                if case .header = block.kind { style.insert(.stronglyEmphasized) }
                if case .codeBlock = block.kind { style.insert(.code) }
                part.inlinePresentationIntent = style.intersection([.stronglyEmphasized, .emphasized, .code, .strikethrough])
                result.append(part)
            }
            for child in block.children { append(child) }
        }
        for block in ChatMarkdownParser.parse(input, isStreaming: prefix.endIndex != source.endIndex) { append(block) }
        return result.characters.isEmpty ? AttributedString(input) : result
    }
}
