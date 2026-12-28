import SwiftUI
import SwiftData
import UIKit
import Combine

// MARK: - Chat Message Model
final class ChatMessageModel: ObservableObject, Identifiable {
    private struct ThinkingParserState {
        enum Mode {
            case undecided
            case normal
            case inThinking
            case afterThinking
        }

        struct ParsedChunk {
            var displayContent = ""
            var thinkingContent = ""
        }

        private static let openTag = "<think>"
        private static let closeTag = "</think>"

        var mode: Mode = .undecided
        var pending: String = ""
        var hasLeadingThink: Bool = false

        mutating func consume(_ chunk: String) -> ParsedChunk {
            guard !chunk.isEmpty else { return ParsedChunk() }

            var parsed = ParsedChunk()
            switch mode {
            case .undecided:
                pending.append(chunk)
                resolveUndecidedMode(into: &parsed)
            case .normal, .afterThinking:
                parsed.displayContent.append(chunk)
            case .inThinking:
                consumeThinkingChunk(chunk, into: &parsed)
            }
            return parsed
        }

        mutating func resolveUndecidedMode(into parsed: inout ParsedChunk) {
            guard !pending.isEmpty else { return }

            if Self.openTag.hasPrefix(pending), pending.count < Self.openTag.count {
                return
            }

            if pending.hasPrefix(Self.openTag) {
                hasLeadingThink = true
                mode = .inThinking

                let remainder = String(pending.dropFirst(Self.openTag.count))
                pending.removeAll(keepingCapacity: true)

                if !remainder.isEmpty {
                    consumeThinkingChunk(remainder, into: &parsed)
                }
                return
            }

            mode = .normal
            parsed.displayContent.append(pending)
            pending.removeAll(keepingCapacity: true)
        }

        mutating func consumeThinkingChunk(_ chunk: String, into parsed: inout ParsedChunk) {
            let incoming = pending + chunk
            pending.removeAll(keepingCapacity: true)

            if let closeRange = incoming.range(of: Self.closeTag) {
                parsed.thinkingContent.append(contentsOf: incoming[..<closeRange.lowerBound])
                mode = .afterThinking

                let remainder = incoming[closeRange.upperBound...]
                if !remainder.isEmpty {
                    parsed.displayContent.append(contentsOf: remainder)
                }
                return
            }

            let overlap = Self.longestClosingTagOverlap(incoming)
            if overlap > 0 {
                let safeEnd = incoming.index(incoming.endIndex, offsetBy: -overlap)
                parsed.thinkingContent.append(contentsOf: incoming[..<safeEnd])
                pending = String(incoming[safeEnd...])
            } else {
                parsed.thinkingContent.append(incoming)
            }
        }

        static func parsed(from raw: String) -> (state: ThinkingParserState, chunk: ParsedChunk) {
            var state = ThinkingParserState()
            let parsed = state.consume(raw)
            return (state, parsed)
        }

        private static func longestClosingTagOverlap(_ text: String) -> Int {
            let maxLength = min(closeTag.count - 1, text.count)
            guard maxLength > 0 else { return 0 }

            for length in stride(from: maxLength, through: 1, by: -1) {
                let suffix = text.suffix(length)
                if closeTag.hasPrefix(String(suffix)) {
                    return length
                }
            }
            return 0
        }
    }

    private struct VariantStorage {
        var displayContent: String
        var thinkingContent: String
        var parserState: ThinkingParserState
        var hasLeadingThink: Bool { parserState.hasLeadingThink }
        var thinkingStartedAt: Date?
        var thinkingClosedAt: Date?
        var failure: ChatReplyFailure?
        var revealedSpoilers: Set<Int> = []

        init(rawContent: String, isUser: Bool, failure: ChatReplyFailure? = nil) {
            // A user can send literal tags, including an incomplete opening tag.
            var parser = ThinkingParserState(mode: isUser ? .normal : .undecided)
            let parsed = parser.consume(rawContent)
            self.displayContent = parsed.displayContent
            self.thinkingContent = parsed.thinkingContent
            self.parserState = parser
            self.thinkingStartedAt = nil
            self.thinkingClosedAt = nil
            self.failure = failure
        }

        mutating func appendChunk(_ chunk: String) {
            let now = Date()

            failure = nil
            let parsed = parserState.consume(chunk)

            if parserState.hasLeadingThink && thinkingStartedAt == nil {
                thinkingStartedAt = now
            }
            if parserState.mode == .afterThinking && thinkingClosedAt == nil {
                thinkingClosedAt = now
            }

            displayContent.append(parsed.displayContent)
            thinkingContent.append(parsed.thinkingContent)
        }

        var thinkingStatusText: String {
            guard let duration = thinkingDurationText else { return "thinking" }
            return "thought for \(duration)"
        }

        var thinkingDurationText: String? {
            guard hasLeadingThink else { return nil }
            guard let started = thinkingStartedAt, let ended = thinkingClosedAt else { return nil }

            let totalSeconds = max(0, Int(ended.timeIntervalSince(started).rounded(.down)))
            if totalSeconds < 60 {
                return "\(totalSeconds) \(pluralized(totalSeconds, singular: "second"))"
            }

            let minutes = totalSeconds / 60
            let seconds = totalSeconds % 60
            if seconds > 0 {
                return "\(minutes) \(pluralized(minutes, singular: "minute")) and \(seconds) \(pluralized(seconds, singular: "second"))"
            }

            return "\(minutes) \(pluralized(minutes, singular: "minute"))"
        }

        private func pluralized(_ value: Int, singular: String) -> String {
            value == 1 ? singular : "\(singular)s"
        }

        mutating func finalizeThinkingIfNeeded(at date: Date) {
            guard hasLeadingThink else { return }
            guard thinkingClosedAt == nil else { return }
            if thinkingStartedAt == nil {
                thinkingStartedAt = date
            }
            thinkingClosedAt = date
        }

        var isThinkingInProgress: Bool {
            hasLeadingThink && thinkingClosedAt == nil
        }

        var isEmptyPlaceholder: Bool {
            // Thinking is transient. Only a visible answer or an error belongs in history.
            failure == nil
                && displayContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private var markdownRenderer = ChatMarkdownRenderer()
    private var thinkingMarkdownRenderer = ChatMarkdownRenderer()

    @MainActor
    var markdownBlocks: [ChatMarkdownBlock] {
        markdownRenderer.render(content, isStreaming: isStreaming)
    }

    @MainActor
    var thinkingMarkdownBlocks: [ChatMarkdownBlock] {
        thinkingMarkdownRenderer.render(thinkingContent, isStreaming: isStreaming && isThinkingInProgress)
    }

    let id: UUID
    let isUser: Bool
    let isGreeting: Bool
    let attachments: [ChatAttachment]
    var timestamp: Date
    private(set) var sendAnimationPending: Bool

    @Published private var variants: [VariantStorage]
    @Published var currentIndex: Int = 0
    @Published private(set) var streamingStartedAt: Date?
    private var regeneration: (previousIndex: Int, startedAt: Date)?

    var isStreaming: Bool { streamingStartedAt != nil }

    var revealedSpoilers: Set<Int> {
        guard variants.indices.contains(currentIndex) else { return [] }
        return variants[currentIndex].revealedSpoilers
    }

    @MainActor
    func revealSpoiler(_ id: Int) {
        guard variants.indices.contains(currentIndex), !revealedSpoilers.contains(id) else { return }
        variants[currentIndex].revealedSpoilers.insert(id)
    }

    private var selectedVariant: VariantStorage? {
        variants.indices.contains(currentIndex) ? variants[currentIndex] : variants.first
    }

    var content: String { selectedVariant?.displayContent ?? "" }
    var thinkingContent: String { selectedVariant?.thinkingContent ?? "" }
    var hasThinkingContent: Bool { selectedVariant?.hasLeadingThink ?? false }
    var thinkingStatusText: String { selectedVariant?.thinkingStatusText ?? "thinking" }
    var thinkingDurationText: String? { selectedVariant?.thinkingDurationText }
    var isThinkingInProgress: Bool { selectedVariant?.isThinkingInProgress ?? false }
    var failure: ChatReplyFailure? { selectedVariant?.failure }

    /// Ephemeral UI state for a finished response. The database, search index
    /// and subsequent requests still see only the answer.
    struct ThinkingPanel {
        let messageID: UUID
        let index: Int
        let answer: String
        let text: String
        let started: Date?
        let ended: Date?
    }

    @MainActor
    var finishedThinkingPanel: ThinkingPanel? {
        guard !isStreaming, !isUser, let variant = selectedVariant, variant.hasLeadingThink,
              !variant.thinkingContent.isEmpty, !variant.isEmptyPlaceholder, variant.failure == nil else { return nil }
        return ThinkingPanel(messageID: id, index: currentIndex, answer: variant.displayContent,
                             text: variant.thinkingContent, started: variant.thinkingStartedAt, ended: variant.thinkingClosedAt)
    }

    @MainActor
    func restoreThinkingPanel(_ panel: ThinkingPanel) {
        guard id == panel.messageID, !isStreaming, !isUser, variants.indices.contains(panel.index) else { return }
        var variant = variants[panel.index]
        guard variant.displayContent == panel.answer, variant.failure == nil, !variant.hasLeadingThink else { return }
        variant.parserState = ThinkingParserState(mode: .afterThinking, hasLeadingThink: true)
        variant.thinkingContent = panel.text
        variant.thinkingStartedAt = panel.started
        variant.thinkingClosedAt = panel.ended
        variants[panel.index] = variant
    }

    var isWaitingForResponse: Bool {
        !isUser
            && isStreaming
            && failure == nil
            && content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var hasPersistableVariant: Bool {
        variants.contains { isUser || !$0.isEmptyPlaceholder }
    }

    var isDiscardableEmptyAssistantPlaceholder: Bool {
        !isUser
            && !isStreaming
            && variants.allSatisfy(\.isEmptyPlaceholder)
    }

    var contentForConversation: String? {
        let canInclude: (VariantStorage) -> Bool = { variant in
            variant.failure == nil && (self.isUser || !variant.isEmptyPlaceholder)
        }
        if variants.indices.contains(currentIndex), canInclude(variants[currentIndex]) {
            return variants[currentIndex].displayContent
        }
        return variants.last(where: canInclude)?.displayContent
    }

    var allVariants: [String] { variants.map(\.displayContent) }
    var hasMultipleVariants: Bool { variants.count > 1 }
    var variantCount: Int { variants.count }
    var scrollTarget: ChatMessageScrollTarget { ChatMessageScrollTarget(self) }

    var showsAssistantControls: Bool {
        guard !isUser, !isGreeting, !isStreaming else { return false }
        if failure != nil { return hasMultipleVariants }
        return !content.isEmpty || hasThinkingContent || hasMultipleVariants
    }

    static func hasVisibleAnswer(in text: String) -> Bool {
        let visible = ThinkingParserState.parsed(from: text).chunk.displayContent
        return !visible.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func initialMessages(greeting: String) -> [ChatMessageModel] {
        let text = CharacterTextFormatting.normalized(greeting)
        guard !text.isEmpty else { return [] }
        let message = ChatMessageModel(content: text, isUser: false, isGreeting: true)
        return message.isDiscardableEmptyAssistantPlaceholder ? [] : [message]
    }

    // Share the parsed variant values, never live edits or view observers, across openings.
    init(restoring saved: ChatMessageModel) {
        id = saved.id
        isUser = saved.isUser
        isGreeting = saved.isGreeting
        attachments = saved.attachments
        timestamp = saved.timestamp
        sendAnimationPending = false
        variants = saved.variants
        currentIndex = saved.currentIndex
    }

    init(
        id: UUID = UUID(),
        content: String,
        isUser: Bool,
        timestamp: Date = Date(),
        variants: [String]? = nil,
        currentIndex: Int = 0,
        restorePersistedFailures: Bool = false,
        messageFormatVersion: Int? = nil,
        variantFailureData: Data? = nil,
        animatesSend: Bool = false,
        isGreeting: Bool = false,
        attachments: [ChatAttachment] = []
    ) {
        let initialVariantTexts = (variants?.isEmpty == false ? variants : [content]) ?? [content]
        let clampedIndex = max(0, min(currentIndex, initialVariantTexts.count - 1))
        var restoredVariants = ChatStoredVariant.restore(
            texts: initialVariantTexts,
            formatVersion: messageFormatVersion,
            failureData: variantFailureData,
            allowsLegacyEnvelope: restorePersistedFailures && !isUser
        ).map { restored in
            return VariantStorage(rawContent: restored.content, isUser: isUser, failure: restored.failure)
        }
        var restoredIndex = clampedIndex

        if restorePersistedFailures && !isUser && restoredVariants.count > 1 {
            let retainedIndices = restoredVariants.indices.filter {
                !restoredVariants[$0].isEmptyPlaceholder
            }
            if !retainedIndices.isEmpty, retainedIndices.count != restoredVariants.count {
                let selectedOriginalIndex = retainedIndices.contains(clampedIndex)
                    ? clampedIndex
                    : retainedIndices[retainedIndices.count - 1]
                restoredIndex = retainedIndices.firstIndex(of: selectedOriginalIndex) ?? 0
                restoredVariants = retainedIndices.map { restoredVariants[$0] }
            }
        }

        self.id = id
        self.isUser = isUser
        self.isGreeting = !isUser && isGreeting
        self.attachments = isUser ? attachments : []
        self.timestamp = timestamp
        self.sendAnimationPending = isUser && animatesSend
        self.variants = restoredVariants
        self.currentIndex = restoredIndex
    }

    @MainActor
    func consumeSendAnimation() -> Bool {
        defer { sendAnimationPending = false }
        return sendAnimationPending
    }

    @MainActor
    func appendChunk(_ chunk: String, to variant: Int) {
        guard variants.indices.contains(variant) else { return }
        variants[variant].appendChunk(chunk)
        if variant == currentIndex, regeneration != nil, !variants[variant].isEmptyPlaceholder {
            commitRegeneration()
        }
        // Prepare already-visible content once per transport batch, before SwiftUI reads it.
        if variant == currentIndex, markdownRenderer.parseCount > 0 {
            _ = markdownRenderer.render(content, isStreaming: isStreaming)
        }
    }

    @MainActor
    func addNewVariant() {
        regeneration = (currentIndex, .now)
        variants.append(VariantStorage(rawContent: "", isUser: isUser))
        currentIndex = variants.count - 1
    }

    private func commitRegeneration() {
        guard let regeneration else { return }
        timestamp = regeneration.startedAt
        self.regeneration = nil
    }

    @MainActor
    func stopStreaming(in messages: inout [ChatMessageModel]) {
        finalizeThinkingNow()
        setStreaming(false)
        _ = discardEmptyCurrentVariant()
        // A stopped thinking panel can still offer Retry in this session.
        // Persistence and the next request both continue to omit it.
        if isDiscardableEmptyAssistantPlaceholder, !thinkingContent.contains(where: { !$0.isWhitespace }) {
            messages.removeAll { $0.id == id }
        }
    }

    @MainActor
    func discardEmptyCurrentVariant() -> Bool {
        guard variants.count > 1,
              variants.indices.contains(currentIndex),
              variants[currentIndex].isEmptyPlaceholder else {
            return false
        }

        variants.remove(at: currentIndex)
        currentIndex = min(regeneration?.previousIndex ?? currentIndex, variants.count - 1)
        regeneration = nil
        return true
    }

    @MainActor
    func switchVariant(offset: Int) {
        guard !variants.isEmpty else { return }
        currentIndex = (currentIndex + offset + variants.count) % variants.count
    }
    
    @MainActor
    func replaceCurrentVariant(with text: String) {
        guard !isStreaming, variants.indices.contains(currentIndex) else { return }
        variants[currentIndex] = VariantStorage(rawContent: text, isUser: isUser)
        commitRegeneration()
    }

    @MainActor
    func finalizeThinkingNow() {
        guard variants.indices.contains(currentIndex) else { return }
        variants[currentIndex].finalizeThinkingIfNeeded(at: .now)
    }

    @MainActor
    func setStreaming(_ value: Bool, at date: Date = .now) {
        guard isStreaming != value else { return }
        streamingStartedAt = value ? date : nil
    }

    /// Only a successful terminal event earns completion feedback; stopping or failing does not.
    @MainActor
    @discardableResult
    func finishStreaming() -> Bool {
        guard isStreaming else { return false }
        setStreaming(false)
        return !isUser && !isGreeting && failure == nil && !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @MainActor
    func setFailure(_ failure: ChatReplyFailure) {
        guard variants.indices.contains(currentIndex) else { return }
        variants[currentIndex].finalizeThinkingIfNeeded(at: .now)
        variants[currentIndex].failure = failure
        commitRegeneration()
        setStreaming(false)
    }

    @MainActor
    func persistenceValues(includeVariants: Bool) -> ChatMessagePersistenceValues? {
        let retainedIndices = variants.indices.filter { isUser || !variants[$0].isEmptyPlaceholder }
        guard !retainedIndices.isEmpty else { return nil }

        let selectedIndex = regeneration?.previousIndex ?? currentIndex
        let persistedIndex = retainedIndices.firstIndex(of: selectedIndex)
            ?? retainedIndices.count - 1
        let storedVariants = retainedIndices.map { index in
            let variant = variants[index]
            return ChatStoredVariant(
                content: variant.displayContent,
                failure: variant.failure
            )
        }

        return ChatMessagePersistenceValues(
            variants: storedVariants,
            selectedIndex: persistedIndex,
            includeVariants: includeVariants
        )
    }

}

enum TokenUsageEstimator {
    static func estimatedTokenCount(for message: ChatMessageEntity) -> Int {
        message.usageTexts.reduce(0) { $0 + estimatedTokenCount(for: $1) }
    }

    static func estimatedTokenCount(for text: String) -> Int {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return 0 }

        return max(1, Int((Double(normalized.utf8.count) / 4.0).rounded(.up)))
    }
}
