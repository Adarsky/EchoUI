import Foundation

/// Protect TeX from both the provisional Markdown completion and CommonMark.
/// Replacing a whole expression (including internal newlines) with the same number
/// of UTF-8 bytes keeps subsequent line ends and spoiler offsets in source units.
struct ChatMarkdownMath {
    private struct Replacement {
        let padding: Int
        let expression: ChatMathExpression?
        let literal: String
    }

    private(set) var markdown: String
    private var replacements: [Unicode.Scalar: Replacement] = [:]

    init(_ source: String, isStreaming: Bool) {
        markdown = source
        guard source.utf8.contains(36) || source.utf8.contains(92) else { return }
        let bytes = Array(source.utf8)
        var marked = bytes
        var nextMarker: UInt32 = 0xE000
        let reserved = Set(source.unicodeScalars.filter { (0xE000...0xF8FF).contains($0.value) || $0 == "\u{0200}" || $0 == "\u{0201}" })
        var fence: (marker: UInt8, length: Int)?
        var code = 0
        var i = 0
        while i < bytes.count {
            if i == 0 || bytes[i - 1] == 10 {
                let end = bytes[i...].firstIndex(of: 10) ?? bytes.count
                let line = bytes[i..<end]
                let body = Self.lineBody(line)
                if body.isEmpty { code = 0 }
                if let marker = body.first, marker == 96 || marker == 126 {
                    let count = body.prefix { $0 == marker }.count
                    if count >= 3, fence != nil || marker != 96 || !body.dropFirst(count).contains(96) {
                        if let active = fence {
                            if active.marker == marker, count >= active.length, body.dropFirst(count).allSatisfy(Self.space) {
                                fence = nil
                            }
                        } else {
                            fence = (marker, count)
                            code = 0
                        }
                        i = end + 1
                        continue
                    }
                }
                if fence != nil || line.starts(with: [32, 32, 32, 32]) || line.first == 9 ||
                    (body.first == 91 && body.contains([93, 58])) {
                    i = end + 1
                    continue
                }
            }

            let byte = bytes[i]
            if byte == 96 {
                let count = bytes[i...].prefix { $0 == 96 }.count
                if code == 0 { code = count } else if code == count { code = 0 }
                i += count
                continue
            }
            if code > 0 { i += 1; continue }
            if byte == 60, i + 1 < bytes.count, !Self.space(bytes[i + 1]), bytes[i + 1] != 60,
               let end = bytes[(i + 1)...].firstIndex(where: { $0 == 62 || $0 == 60 || $0 == 10 }), bytes[end] == 62 {
                i = end + 1
                continue
            }
            if byte == 93, i + 1 < bytes.count, bytes[i + 1] == 40 {
                // Markdown link and image destinations, including balanced parentheses.
                i += 2
                var depth = 1
                while i < bytes.count, depth > 0, bytes[i] != 10 {
                    if bytes[i] == 92 { i += 2; continue }
                    if bytes[i] == 40 { depth += 1 }
                    if bytes[i] == 41 { depth -= 1 }
                    i += 1
                }
                continue
            }

            guard byte == 36 || byte == 92 else { i += 1; continue }
            if i + 1 == bytes.count {
                // A single slash or dollar can be the first half of a delimiter.
                if isStreaming { marked.removeLast() }
                break
            }
            let next = bytes[i + 1]
            let slash = byte == 92
            if slash && next != 40 && next != 91 {
                i += next == 10 ? 1 : 2
                continue
            }
            let display = slash ? next == 91 : next == 36
            let singleDollar = !slash && !display
            if singleDollar && Self.space(next) { i += 1; continue }
            let length = singleDollar ? 1 : 2
            let start = i + length
            // An escaped task checkbox must never pair with a later display formula.
            if slash && display && bytes.count > start + 1 && bytes[start + 1] == 93 && [32, 88, 120].contains(bytes[start]) {
                i = start
                continue
            }
            let close: [UInt8] = slash ? [92, display ? 93 : 41] : (display ? [36, 36] : [36])
            var end = start
            while end < bytes.count {
                let value = bytes[end]
                if value == 10 && (!display || (end + 1 < bytes.count && bytes[end + 1] == 10)) { break }
                if singleDollar, value == 96 || (value == 93 && bytes[end...].starts(with: [93, 40])) { break }
                if value == 60, bytes[end...].starts(with: "<spoiler>".utf8) || bytes[end...].starts(with: "</spoiler>".utf8) { break }
                if value == close[0], bytes[end...].starts(with: close) { break }
                if value == 92, end + 1 < bytes.count, bytes[end + 1] != 10 { end += 1 }
                end += 1
            }

            let complete = end < bytes.count && bytes[end] == close[0]
            // "$5 and $10" contains two prices. A closing marker cannot have
            // whitespace on its left or the beginning of a price on its right.
            if singleDollar && complete && (Self.space(bytes[end - 1]) || (end + 1 < bytes.count && Self.digit(bytes[end + 1]))) {
                i += 1
                continue
            }
            if !complete {
                if singleDollar && Self.isPrice(bytes[start..<end], isStreaming: isStreaming) {
                    i += 1
                    continue
                }
                if isStreaming && end == bytes.count {
                    marked.removeSubrange(i...)
                    break
                }
                if !slash && (end - i < 3 || end < bytes.count) {
                    i = end
                    continue
                }
            }
            let stop = complete ? end + length : end
            let inner = String(decoding: bytes[start..<end], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            let marker: Unicode.Scalar
            if stop - i == 2 {
                // A stopped stream ending immediately after "\(" or "\[" still
                // needs both characters kept verbatim instead of a Markdown escape.
                marker = display ? "\u{0200}" : "\u{0201}"
                if reserved.contains(marker) { i = stop; continue }
            } else {
                while nextMarker <= 0xF8FF, let scalar = Unicode.Scalar(nextMarker), reserved.contains(scalar) { nextMarker += 1 }
                guard nextMarker <= 0xF8FF, let scalar = Unicode.Scalar(nextMarker) else { break }
                marker = scalar
                nextMarker += 1
            }
            let padding = stop - i - marker.utf8.count
            let expression = complete && !inner.isEmpty ? ChatMathExpression(source: inner, isDisplay: display) : nil
            replacements[marker] = Replacement(padding: padding, expression: expression,
                                               literal: String(decoding: bytes[i..<stop], as: UTF8.self))
            marked.replaceSubrange(i..<i + marker.utf8.count, with: marker.utf8)
            for index in (i + marker.utf8.count)..<stop { marked[index] = 120 }
            i = stop
        }
        if !replacements.isEmpty || marked.count != bytes.count {
            markdown = String(decoding: marked, as: UTF8.self)
        }
    }

    func restoring(_ fragment: AttributedString) -> AttributedString {
        guard !replacements.isEmpty, let run = fragment.runs.first else { return fragment }
        let scalars = fragment.unicodeScalars
        var start = scalars.startIndex
        var cursor = start
        var result = AttributedString()
        while cursor < scalars.endIndex {
            let scalar = scalars[cursor]
            guard let replacement = replacements[scalar],
                  let end = scalars.index(cursor, offsetBy: replacement.padding + 1, limitedBy: scalars.endIndex) else {
                scalars.formIndex(after: &cursor)
                continue
            }
            result.append(AttributedString(fragment[start..<cursor]))
            if let expression = replacement.expression,
               run.inlinePresentationIntent?.contains(.code) != true, run.imageURL == nil {
                var value = AttributedString("\u{FFFC}", attributes: run.attributes)
                value[ChatMathAttribute.self] = expression
                result.append(value)
            } else {
                result.append(AttributedString(replacement.literal, attributes: run.attributes))
            }
            start = end
            cursor = end
        }
        guard start != scalars.startIndex else { return fragment }
        result.append(AttributedString(fragment[start...]))
        return result
    }

    private static func lineBody(_ line: ArraySlice<UInt8>) -> ArraySlice<UInt8> {
        let body = line.drop { space($0) || $0 == 62 }
        let count = body.prefix(while: digit).count
        let rest = body.dropFirst(count)
        if let marker = rest.first, rest.count > 1, space(rest[rest.startIndex + 1]),
           count == 0 ? [45, 43, 42].contains(marker) : [46, 41].contains(marker) {
            return rest.dropFirst().drop(while: space)
        }
        return body
    }

    private static func isPrice(_ suffix: ArraySlice<UInt8>, isStreaming: Bool) -> Bool {
        guard let first = suffix.first, digit(first) else { return false }
        let remainder = suffix.drop { digit($0) || $0 == 46 || $0 == 44 }
        guard let next = remainder.first else { return !isStreaming }
        guard space(next) else { return false }
        // Keep arithmetic such as "$2 + 2$" eligible, while consuming "$5 at ..." as prose.
        guard let following = remainder.drop(while: space).first else { return !isStreaming }
        return (65...90).contains(following) || (97...122).contains(following) || following >= 128 || following == 36
    }

    private static func digit(_ byte: UInt8) -> Bool { (48...57).contains(byte) }
    private static func space(_ byte: UInt8) -> Bool { byte == 32 || byte == 9 || byte == 10 || byte == 13 }
}
