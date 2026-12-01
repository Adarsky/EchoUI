import Foundation

enum ChatSpoilerAttribute: AttributedStringKey {
    typealias Value = Int
    static let name = "ChatMarkdown.Spoiler"
}

struct ChatSpoilerScope: Equatable {
    private(set) var id: Int?
    private var depth = 0

    mutating func apply(_ tag: ChatSpoilerTag, at offset: Int) {
        switch tag {
        case .open:
            if depth == 0 { id = offset }
            depth += 1
        case .close:
            if depth > 0 { depth -= 1 }
            if depth == 0 { id = nil }
        }
    }
}

enum ChatSpoilerTag: String {
    case open = "<spoiler>"
    case close = "</spoiler>"

    // A standalone HTML tag would make CommonMark swallow the next lines as raw HTML.
    // These equal-byte-length autolinks keep the Markdown tree and source positions intact.
    private var marker: String {
        switch self {
        case .open: "<sp:open>"
        case .close: "<sp:close>"
        }
    }

    static func markdown(_ source: String, bytes: [UInt8], lineEnds: [Int],
                         options: AttributedString.MarkdownParsingOptions) throws -> (AttributedString, [Int: Self]) {
        var markers: [Int: Self] = [:]
        if source.contains(Self.open.rawValue) || source.contains(Self.close.rawValue) {
            var start = 0
            let containerPrefix = " \t>+-*.)0123456789".utf8
            let whitespace = " \t\r\n".utf8
            for end in lineEnds {
                let body = bytes[start..<end].drop(while: containerPrefix.contains)
                if body.first == 60, let tag = [Self.open, .close].first(where: {
                    body.starts(with: $0.rawValue.utf8) && body.dropFirst($0.rawValue.utf8.count).allSatisfy(whitespace.contains)
                }) {
                    markers[body.startIndex] = tag
                }
                start = end
            }
        }
        guard !markers.isEmpty else { return (try AttributedString(markdown: source, options: options), [:]) }

        var marked = bytes
        for (start, tag) in markers {
            marked.replaceSubrange(start..<start + tag.rawValue.utf8.count, with: tag.marker.utf8)
        }
        let probe = try AttributedString(markdown: String(decoding: marked, as: UTF8.self), options: options)
        var recognized: [Int: Self] = [:]
        for run in probe.runs where run.link?.scheme == "sp" {
            guard let p = run.markdownSourcePosition, p.startLine > 0, p.startLine <= lineEnds.count else { continue }
            let start = (p.startLine == 1 ? 0 : lineEnds[p.startLine - 2]) + p.startColumn - 2
            if let tag = markers[start] { recognized[start] = tag }
        }
        if recognized.count == markers.count { return (probe, recognized) }

        // Code fences, inline code and escaped tags must retain their original literal text.
        for (start, tag) in markers where recognized[start] == nil {
            marked.replaceSubrange(start..<start + tag.rawValue.utf8.count, with: tag.rawValue.utf8)
        }
        return (try AttributedString(markdown: String(decoding: marked, as: UTF8.self), options: options), recognized)
    }
}
