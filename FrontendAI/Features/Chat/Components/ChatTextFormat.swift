import Foundation

enum ChatTextFormat: CaseIterable {
    case bold, italic, strikethrough, code, spoiler

    struct Edit {
        let range: NSRange
        let replacement: String
        let selection: NSRange
        let removing: Bool
    }

    func edit(in text: String, selection: NSRange) -> Edit? {
        guard selection.location >= 0, selection.length > 0,
              selection.location <= text.utf16.count - selection.length,
              let range = Range(selection, in: text),
              let first = text[range].firstIndex(where: { !$0.isWhitespace }),
              let last = text[range].lastIndex(where: { !$0.isWhitespace }) else { return nil }
        var content = text[first...last]
        // Markup inside a code span would be displayed literally, including spoiler tags.
        if let code = enclosingCodeSpan(around: content, in: text) {
            if self == .code { return removingMarkers(from: code, in: text) }
            content = code
        }
        let (open, close) = markers(for: content)
        let before = text[..<content.startIndex], after = text[content.endIndex...]

        // A word selected by double-tap excludes its markers. Select All includes them.
        if self != .code, before.hasSuffix(open), after.hasPrefix(close) {
            let start = before.dropLast(open.count).endIndex
            let end = after.dropFirst(close.count).startIndex
            if let edit = removingMarkers(from: text[start..<end], in: text) { return edit }
        }
        if let edit = removingMarkers(from: content, in: text) { return edit }

        let target = NSRange(content.startIndex..<content.endIndex, in: text)
        return Edit(range: target, replacement: "\(open)\(content)\(close)",
                    selection: NSRange(location: target.location + open.utf16.count, length: target.length),
                    removing: false)
    }

    private func enclosingCodeSpan(around content: Substring, in text: String) -> Substring? {
        let before = text[..<content.startIndex], after = text[content.endIndex...]
        // Only consume the spaces we add to isolate backticks in the code itself.
        // In `one` and `two` the intervening word is ordinary text.
        let padded = content.first == "`" || content.last == "`"
        guard !padded || (before.last == " " && after.first == " ") else { return nil }
        let padding = padded ? 1 : 0
        let ticks = before.dropLast(padding).reversed().prefix { $0 == "`" }.count
        guard ticks > 0, after.dropFirst(padding).prefix(while: { $0 == "`" }).count == ticks,
              !content.contains(String(repeating: "`", count: ticks)) else { return nil }
        let start = before.dropLast(ticks + padding).endIndex
        let end = after.dropFirst(ticks + padding).startIndex
        guard text[..<start].last != "\\" else { return nil }
        return text[start..<end]
    }

    private func markers(for content: Substring) -> (String, String) {
        switch self {
        case .bold: return ("**", "**")
        case .italic: return ("*", "*")
        case .strikethrough: return ("~~", "~~")
        case .spoiler: return (ChatSpoilerTag.open.rawValue, ChatSpoilerTag.close.rawValue)
        case .code:
            // A code span must use a longer delimiter than any run in the selection.
            var longest = 0, run = 0
            for character in content {
                run = character == "`" ? run + 1 : 0
                longest = max(longest, run)
            }
            let ticks = String(repeating: "`", count: longest + 1)
            let space = content.first == "`" || content.last == "`" ? " " : ""
            return (ticks + space, space + ticks)
        }
    }

    private func removingMarkers(from marked: Substring, in text: String) -> Edit? {
        let (open, close): (String, String)
        if self == .code {
            let ticks = String(marked.prefix { $0 == "`" })
            guard !ticks.isEmpty, marked.hasSuffix(ticks) else { return nil }
            let padding = marked.dropFirst(ticks.count).first == " " && marked.dropLast(ticks.count).last == " "
                ? " " : ""
            (open, close) = (ticks + padding, padding + ticks)
        } else {
            (open, close) = markers(for: marked)
        }
        guard marked.hasPrefix(open), marked.hasSuffix(close) else { return nil }
        let inner = marked.dropFirst(open.count).dropLast(close.count)
        guard inner.first?.isWhitespace == false, inner.last?.isWhitespace == false,
              text[..<marked.startIndex].last != "\\", inner.last != "\\" || self == .code else { return nil }

        // **bold** is not italic, but ***both*** is.
        if self == .italic {
            let stars = text[..<inner.startIndex].reversed().prefix { $0 == "*" }.count
                + inner.prefix { $0 == "*" }.count
            guard stars == 1 || stars == 3 else { return nil }
        } else if inner.contains(close) {
            // A selection spanning separate formatted words has no single wrapper to remove.
            return nil
        }
        let target = NSRange(marked.startIndex..<marked.endIndex, in: text)
        return Edit(range: target, replacement: String(inner),
                    selection: NSRange(location: target.location, length: inner.utf16.count),
                    removing: true)
    }
}
