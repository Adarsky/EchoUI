import Foundation

/// Only the recent visible tail is animated. Old text and Markdown-only changes never restart it.
struct ChatTextRevealState {
    struct Span: Equatable {
        /// UTF-16 offsets are directly usable by TextKit, without rescanning the old text per range.
        var range: Range<Int>
        let start: TimeInterval
    }

    static let duration: TimeInterval = 0.4
    static let stagger: TimeInterval = 0.12
    private(set) var text = ""
    private(set) var spans: [Span] = []

    mutating func update(_ newText: String, enabled: Bool, now: TimeInterval) {
        spans.removeAll { now >= $0.start + Self.duration }
        guard enabled else {
            text = newText
            spans.removeAll()
            return
        }
        guard !text.utf8.elementsEqual(newText.utf8) else { return }
        let prefixCount = zip(text, newText).prefix(while: {
            $0.unicodeScalars.elementsEqual($1.unicodeScalars)
        }).count
        let prefixEnd = newText.index(newText.startIndex, offsetBy: prefixCount)
        let prefixLength = newText[..<prefixEnd].utf16.count
        spans = spans.compactMap { span in
            guard span.range.lowerBound < prefixLength else { return nil }
            return Span(range: span.range.lowerBound..<min(span.range.upperBound, prefixLength), start: span.start)
        }
        let added = Array(newText[prefixEnd...])
        // Bound layout runs/layers even if the server delivers one very large batch.
        let groupSize = max(12, (added.count + 11) / 12)
        var start = 0
        var utf16Offset = prefixLength
        while start < added.count {
            var end = min(start + groupSize, added.count)
            while end < added.count, !added[end - 1].isWhitespace { end += 1 }
            let delay = Self.stagger * Double(start) / Double(max(1, added.count))
            let length = added[start..<end].reduce(0) { $0 + String($1).utf16.count }
            spans.append(Span(range: utf16Offset..<(utf16Offset + length), start: now + delay))
            utf16Offset += length
            start = end
        }
        if spans.count > 48 { spans.removeFirst(spans.count - 48) }
        text = newText
    }

    static func opacity(at time: TimeInterval, start: TimeInterval) -> Double {
        let progress = min(1, max(0, (time - start) / duration))
        return progress * progress * (3 - 2 * progress)
    }
}
