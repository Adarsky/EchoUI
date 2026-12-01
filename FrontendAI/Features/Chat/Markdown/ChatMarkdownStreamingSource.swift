import Foundation

/// A display-only completion of the mutable Markdown tail. Never saved or sent to the API.
enum ChatMarkdownStreamingSource {
    private struct Delimiter {
        let marker: Character
        var count: Int
    }

    // Provisional formatting is optional. A fixed work budget keeps adversarial or
    // deeply unfinished syntax from repeatedly rescanning text or exhausting the stack.
    private static let maximumCompletionPasses = 8
    private static let maximumCompletionBytes = 256 * 1_024

    private enum Completion {
        case finished(String)
        case retry(String)
    }

    static func completing(_ source: String) -> String {
        guard source.utf8.count <= maximumCompletionBytes else { return source }
        var candidate = source
        for _ in 0..<maximumCompletionPasses {
            switch completionPass(candidate) {
            case let .finished(completed): return completed
            case let .retry(rewritten): candidate = rewritten
            }
        }
        // Exact Markdown is preferable to unbounded speculative formatting.
        return source
    }

    private static func completionPass(_ source: String) -> Completion {
        let characters = Array(source)
        var delimiters: [Delimiter] = []
        var codeLength = 0
        var partialCodeClose = 0
        var fence: Delimiter?
        var index = 0
        var lineStart = 0
        var pendingBracket: Int?
        var hasRemainingAngleClose = true

        while index < characters.count {
            if index == lineStart {
                let end = characters[index...].firstIndex(of: "\n") ?? characters.count
                let line = characters[index..<end]
                var body = line.drop(while: { $0 == " " || $0 == "\t" || $0 == ">" })
                if let marker = body.first, ["-", "+", "*"].contains(marker),
                   body.dropFirst().first?.isWhitespace == true {
                    body = body.dropFirst().drop(while: \.isWhitespace)
                } else {
                    let digits = body.prefix(while: \.isNumber).count
                    if digits > 0, let marker = body.dropFirst(digits).first, marker == "." || marker == ")",
                       body.dropFirst(digits + 1).first?.isWhitespace == true {
                        body = body.dropFirst(digits + 1).drop(while: \.isWhitespace)
                    }
                }
                let rule = line.filter { !$0.isWhitespace }
                if let marker = rule.first, ["*", "_", "-"].contains(marker),
                   rule.count >= 3, rule.allSatisfy({ $0 == marker }) {
                    index = min(end + 1, characters.count)
                    lineStart = index
                    continue
                }
                if body.isEmpty {
                    delimiters.removeAll()
                    pendingBracket = nil
                }
                if body.first == "[", let endLabel = body.firstIndex(of: "]"),
                   body.index(after: endLabel) < body.endIndex, body[body.index(after: endLabel)] == ":" {
                    index = min(end + 1, characters.count)
                    lineStart = index
                    continue
                }
                if let marker = body.first, marker == "`" || marker == "~" {
                    let count = body.prefix(while: { $0 == marker }).count
                    if count >= 3, fence != nil || marker != "`" || !body.dropFirst(count).contains("`") {
                        if let active = fence {
                            if active.marker == marker, count >= active.count,
                               body.dropFirst(count).allSatisfy(\.isWhitespace) { fence = nil }
                        } else {
                            fence = Delimiter(marker: marker, count: count)
                            delimiters.removeAll()
                            codeLength = 0
                        }
                        index = min(end + 1, characters.count)
                        lineStart = index
                        continue
                    }
                }
                if fence != nil || line.starts(with: [" ", " ", " ", " "]) || line.first == "\t" {
                    index = min(end + 1, characters.count)
                    lineStart = index
                    continue
                }
            }

            let character = characters[index]
            if character == "\n" { lineStart = index + 1 }
            if character == "\\", codeLength == 0 {
                index += min(2, characters.count - index)
                continue
            }
            if character == "`" {
                let count = characters[index...].prefix(while: { $0 == "`" }).count
                if codeLength == 0 {
                    if index + count == characters.count { return .retry(String(characters[..<index])) }
                    codeLength = count
                }
                else if codeLength == count { codeLength = 0 }
                else if index + count == characters.count, count < codeLength { partialCodeClose = count }
                index += count
                continue
            }
            if codeLength > 0 { index += 1; continue }

            // Autolink destinations and HTML attributes are not emphasis delimiters.
            if character == "<", characters.count - index < 10, index == 0 || characters[index - 1] != "<" {
                let suffix = String(characters[index...])
                if (suffix != "<spoiler>" && "<spoiler>".hasPrefix(suffix)) || "</spoiler>".hasPrefix(suffix) {
                    return .retry(String(characters[..<index]))
                }
            }
            if character == "<", hasRemainingAngleClose {
                if let end = characters[index...].firstIndex(of: ">") {
                    index = end + 1
                    continue
                }
                // No later '<' can find a closing '>'; scan the suffix only once.
                hasRemainingAngleClose = false
            }

            if character == "[" { pendingBracket = index }
            if character == "]", let bracket = pendingBracket {
                if index + 1 < characters.count, characters[index + 1] == "(" {
                    var cursor = index + 2
                    var depth = 1
                    var quote: Character?
                    while cursor < characters.count, depth > 0 {
                        if characters[cursor] == "\\" { cursor += 2; continue }
                        if let activeQuote = quote {
                            if characters[cursor] == activeQuote { quote = nil }
                            cursor += 1
                            continue
                        }
                        if ["\"", "'"].contains(characters[cursor]), characters[cursor - 1].isWhitespace {
                            quote = characters[cursor]
                            cursor += 1
                            continue
                        }
                        if characters[cursor] == "(" { depth += 1 }
                        if characters[cursor] == ")" { depth -= 1 }
                        cursor += 1
                    }
                    if depth > 0 {
                        let start = bracket > 0 && characters[bracket - 1] == "!" ? bracket - 1 : bracket
                        return .retry(String(characters[..<start]) + String(characters[(bracket + 1)..<index]))
                    }
                    index = cursor
                    pendingBracket = nil
                    continue
                }
                pendingBracket = nil
            }

            guard character == "*" || character == "_" || character == "~" else {
                index += 1
                continue
            }
            let count = characters[index...].prefix(while: { $0 == character }).count
            let previous = index > 0 ? characters[index - 1] : nil
            let next = index + count < characters.count ? characters[index + count] : nil
            let previousSpace = previous?.isWhitespace ?? true
            let nextSpace = next?.isWhitespace ?? true
            let previousPunctuation = previous.map(isPunctuation) ?? false
            let nextPunctuation = next.map(isPunctuation) ?? false
            let leftFlanking = !nextSpace && (!nextPunctuation || previousSpace || previousPunctuation)
            let rightFlanking = !previousSpace && (!previousPunctuation || nextSpace || nextPunctuation)
            let canOpen = leftFlanking && (character != "_" || !rightFlanking || previousPunctuation)
            let canClose = rightFlanking && (character != "_" || !leftFlanking || nextPunctuation)
            var remaining = count
            if character != "~" || count == 2 {
                if canClose {
                    while remaining > 0, let last = delimiters.last, last.marker == character {
                        let consumed = min(remaining, last.count)
                        remaining -= consumed
                        delimiters[delimiters.count - 1].count -= consumed
                        if delimiters.last?.count == 0 { delimiters.removeLast() }
                    }
                }
                if remaining > 0, canOpen {
                    delimiters.append(Delimiter(marker: character, count: remaining))
                } else if remaining > 0, next == nil, previousSpace {
                    // A just-arrived opening marker has no visible content yet.
                    return .retry(String(characters[..<index]))
                }
            }
            index += count
        }

        guard fence == nil else { return .finished(source) }
        if let bracket = pendingBracket, codeLength == 0 {
            let start = bracket > 0 && characters[bracket - 1] == "!" ? bracket - 1 : bracket
            return .retry(String(characters[..<start]) + String(characters[(bracket + 1)...]))
        }
        let suffix = String(repeating: "`", count: codeLength - partialCodeClose)
            + delimiters.reversed().map { String(repeating: String($0.marker), count: $0.count) }.joined()
        guard !suffix.isEmpty else { return .finished(source) }
        let trailing = characters.reversed().prefix(while: \.isWhitespace).count
        let boundary = characters.count - trailing
        return .finished(String(characters[..<boundary]) + suffix + String(characters[boundary...]))
    }

    private static func isPunctuation(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy {
            CharacterSet.punctuationCharacters.contains($0) || CharacterSet.symbols.contains($0)
        }
    }
}
