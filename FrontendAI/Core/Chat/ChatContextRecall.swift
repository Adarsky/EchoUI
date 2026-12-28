import Foundation

/// Local lookup within the checkpointed prefix of this story only.
enum ChatContextRecall {
    static let maxPins = 4
    static func pinBudget(contextLength: Int?) -> Int {
        min(2_048, (contextLength ?? ChatCompactionPlan.defaultWindow) / 6)
    }

    private static let stopWords: Set<String> = [
        "this", "that", "there", "what", "when", "where", "with", "have", "will", "from",
        "continue", "repeat", "which", "would", "could", "your", "about", "tell", "again", "remember", "please",
        "продолжай", "продолжи", "повтори", "это", "что", "как", "когда", "было", "меня", "тебя", "где", "напомни", "помнишь",
        "мне", "его", "она", "они", "еще", "или", "тогда", "который", "пожалуйста"
    ]

    private static func words(_ text: String) -> [String] {
        let parts: [Substring] = text.lowercased().split { !$0.isLetter && !$0.isNumber }
        return parts.compactMap { part -> String? in
            guard part.count >= 3 || part.first?.isNumber == true else { return nil }
            let word = String(part)
            return stopWords.contains(word) ? nil : word
        }
    }

    static func quotes(in lines: [ChatArchiveLine], query: String, pinned: [UUID],
                       budget: Int) -> [String] {
        guard !lines.isEmpty else { return [] }
        var result: [Int: String] = [:]
        if !pinned.isEmpty {
            for line in lines where pinned.contains(line.id) {
                result[line.number] = line.quoted()
            }
        }
        guard budget > 0, !query.isEmpty else { return result.sortedQuotes }

        // Reserve room for both matches before adding neighboring turns. A
        // lengthy neighboring answer shouldn't crowd out an explicit reference.
        var remaining = budget
        let matches = lookup(lines, query: query)
        func include(_ index: Int, term: String?, allowance: Int) {
            let line = lines[index]
            guard result[line.number] == nil, allowance >= 16,
                  let quote = excerpt(line, around: term, limit: min(allowance, 384)) else { return }
            result[line.number] = quote
            remaining -= TokenUsageEstimator.estimatedTokenCount(for: quote)
        }
        for (offset, hit) in matches.enumerated() {
            include(hit.index, term: hit.term, allowance: remaining / (matches.count - offset))
        }
        for hit in matches {
            let line = lines[hit.index]
            let neighbor = hit.index + (line.isUser ? 1 : -1)
            if lines.indices.contains(neighbor), lines[neighbor].isUser != line.isUser {
                include(neighbor, term: nil, allowance: remaining)
            }
        }
        return result.sortedQuotes
    }

    private static func lookup(_ lines: [ChatArchiveLine], query: String) -> [(index: Int, term: String?)] {
        // A message number is still a reference next to punctuation, e.g.
        // "Compare (#2,#35)." Don't also treat those numbers as search terms.
        let references = Set(query.split(separator: "#", omittingEmptySubsequences: false)
            .dropFirst().compactMap { Int($0.prefix(while: \.isNumber)) })
        if !references.isEmpty {
            let exact = lines.indices.lazy.filter { references.contains(lines[$0].number) }.prefix(2)
            if !exact.isEmpty { return exact.map { ($0, nil) } }
        }
        let terms = Set(words(String(query.prefix(2_048))).prefix(32)).subtracting(references.map(String.init))
        guard !terms.isEmpty else { return [] }

        // Scan only for the query terms. Constructing a set of every word in
        // every archived message is costly even when there are no matches.
        let vocabulary = terms.map {
            NSRegularExpression.escapedPattern(for: $0.precomposedStringWithCanonicalMapping)
        }.joined(separator: "|")
        guard let pattern = try? NSRegularExpression(
            pattern: "(?<![\\p{L}\\p{M}\\p{N}])(?:\(vocabulary))(?![\\p{L}\\p{M}\\p{N}])",
            options: .caseInsensitive
        ) else { return [] }

        var counts: [String: Int] = [:]
        var hits: [(index: Int, terms: Set<String>)] = []
        for (index, line) in lines.enumerated() {
            var matches: Set<String> = []
            let content = line.text.precomposedStringWithCanonicalMapping
            pattern.enumerateMatches(in: content, range: NSRange(content.startIndex..., in: content)) { match, _, stop in
                guard let match, let range = Range(match.range, in: content) else { return }
                matches.insert(content[range].lowercased())
                if matches.count == terms.count { stop.pointee = true }
            }
            guard !matches.isEmpty else { continue }
            for word in matches { counts[word, default: 0] += 1 }
            hits.append((index, matches))
        }
        var ranked: [(index: Int, score: Double, term: String?)] = []
        for hit in hits {
            var score = 0.0
            var rarest: String?
            var minimum = Int.max
            for term in hit.terms.sorted() {
                let count = counts[term] ?? 0
                score += log(Double(lines.count + 1) / Double(count + 1))
                if count < minimum {
                    minimum = count
                    rarest = term
                }
            }
            if score > 0.6 { ranked.append((hit.index, score, rarest)) }
        }
        ranked.sort {
            $0.score == $1.score ? $0.index > $1.index : $0.score > $1.score
        }
        return ranked.prefix(2).map { ($0.index, $0.term) }
    }

    private static func excerpt(_ line: ChatArchiveLine, around term: String?, limit: Int) -> String? {
        let text = line.text
        let byteLimit = limit * 4
        if text.utf8.count <= byteLimit {
            let whole = line.quoted()
            if whole.utf8.count <= byteLimit { return whole }
        }
        // Measure the escaped, labeled text. Character counts alone can silently
        // drop a matching passage containing emoji, CJK text or lots of quotes.
        let match = term.flatMap { text.range(of: $0, options: .caseInsensitive)?.lowerBound } ?? text.startIndex
        var radius = byteLimit / 2
        while radius > 0 {
            let start = text.index(match, offsetBy: -radius, limitedBy: text.startIndex) ?? text.startIndex
            let end = text.index(start, offsetBy: radius * 2, limitedBy: text.endIndex) ?? text.endIndex
            let value = (start == text.startIndex ? "" : "…") + text[start..<end] + (end == text.endIndex ? "" : "…")
            let quote = line.quoted(value)
            if quote.utf8.count <= byteLimit { return quote }
            radius /= 2
        }
        return nil
    }
}

private extension Dictionary where Key == Int, Value == String {
    var sortedQuotes: [String] { keys.sorted().compactMap { self[$0] } }
}
