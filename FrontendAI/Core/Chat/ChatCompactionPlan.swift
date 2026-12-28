import Foundation

enum ChatCompactionError: LocalizedError, Equatable {
    case changed, saveFailed, tooLarge, invalidSummary, notSmaller, unavailable
    var errorDescription: String? {
        switch self {
        case .changed: "The story or API changed. Open the story and try again."
        case .saveFailed: "Couldn’t save the summary. Your previous context is unchanged."
        case .tooLarge: "This context doesn’t fit. Choose a model with a larger window or shorten the focus."
        case .invalidSummary: "The model didn’t return a complete summary. Try another model."
        case .notSmaller: "The summary would use more space than it saves. Try later in the story."
        case .unavailable: "Select an API and a model to compact this story."
        }
    }
}

struct ChatCompactionPlan: Sendable {
    let through: Int
    let signature: Data
    let previous: ChatContextMemory.Checkpoint?
    let lines: [ChatArchiveLine]
    let recentCount: Int
    let chatWindow: Int

    static let defaultWindow = 8_192
    static let automaticFraction = 0.75
    // A first checkpoint adds an archive notice and a fixed handling rule.
    // Never charge for a call that cannot offset even this cost.
    var overhead: Int { previous == nil ? 90 : 0 }

    static func command(_ text: String) -> String? {
        let parts = text.split(maxSplits: 1, whereSeparator: \.isWhitespace)
        guard parts.first?.lowercased() == "/compact" else { return nil }
        return parts.count == 2 ? String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }

    static func shouldCompact(_ messages: [ChatMessageModel], payload: [ChatPayloadMessage],
                              memory: ChatContextMemory, contextLength: Int?) -> Bool {
        guard memory.automatic else { return false }
        let covered = memory.validCheckpoint(in: messages[...])?.through ?? 0
        if messages.count - covered >= ChatConversationContext.historyLimit { return true }
        let tokens = ChatConversationContext.tokenEstimate(payload)
        return tokens >= Int(Double(contextLength ?? defaultWindow) * automaticFraction)
    }

    /// Keep a suffix of intact user turns. Include older messages even if the
    /// ordinary 300-message transport limit has already hidden them from the API.
    static func make(messages: [ChatMessageModel], memory: ChatContextMemory,
                     contextLength: Int?, systemPrompt: String, rebuild: Bool = false) -> Self? {
        let turns = messages.indices.filter { messages[$0].isUser && messages[$0].contentForConversation != nil }
        guard turns.count >= 2, let last = turns.last else { return nil }
        let window = contextLength ?? defaultWindow
        let available = max(0, window - TokenUsageEstimator.estimatedTokenCount(for: systemPrompt))
        let keepBudget = min(8_192, available / 3)
        let keepTurns = min(6, max(1, turns.count / 3))
        var cut = messages.endIndex
        var tokens = 0
        for start in turns.suffix(keepTurns).reversed() {
            let cost = messages[start..<cut].reduce(0) { count, message in
                count + TokenUsageEstimator.estimatedTokenCount(for: message.contentForConversation ?? "") + 6
            }
            if start != last && (tokens + cost > keepBudget || messages.count - start > 100) { break }
            tokens += cost
            cut = start
        }
        let checkpoint = memory.validCheckpoint(in: messages[...])
        if rebuild, let checkpoint {
            // A larger chat window must not move existing pins out of the archive.
            cut = min(last, max(checkpoint.through, cut))
        }
        let previous = rebuild ? nil : checkpoint
        let first = previous?.through ?? 0
        guard cut > first else { return nil }
        let lines = ChatArchiveLine.lines(messages[first..<cut])
        guard !lines.isEmpty else { return nil }
        let plan = Self(through: cut, signature: ChatContextMemory.signature(messages.prefix(cut)),
                        previous: previous, lines: lines, recentCount: messages.count - cut, chatWindow: window)
        return plan.sourceTokens > plan.overhead + 1 ? plan : nil
    }

    var sourceTokens: Int {
        lines.reduce(TokenUsageEstimator.estimatedTokenCount(for: previous?.text ?? "")) {
            $0 + TokenUsageEstimator.estimatedTokenCount(for: $1.text) + 6
        }
    }
}
