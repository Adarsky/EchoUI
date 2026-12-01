import Foundation
import Testing
@testable import FrontendAI

struct ThinkingStatusTests {
    @Test
    func phrasesChangeAtFixedBoundaries() {
        #expect(ThinkingStatus.phrase(after: 6.99) == nil)
        #expect(ThinkingStatus.phrase(after: 7) == "Connecting the dots")
        #expect(ThinkingStatus.phrase(after: 11.99) == "Connecting the dots")
        #expect(ThinkingStatus.phrase(after: 12) == "Untangling a thought")
        #expect(ThinkingStatus.phrase(after: 17) == "Trying another angle")
        #expect(ThinkingStatus.phrase(after: 32) == "Connecting the dots")
    }

    @Test
    @MainActor
    func requestClockSurvivesReasoningChunksAndRestartsForRegeneration() {
        let reply = ChatMessageModel(content: "", isUser: false)
        let first = Date(timeIntervalSinceReferenceDate: 100)
        let next = first.addingTimeInterval(60)

        reply.setStreaming(true, at: first)
        reply.appendChunk("<think>First thought", to: reply.currentIndex)
        reply.setStreaming(true, at: next)
        #expect(reply.streamingStartedAt == first)

        reply.appendChunk("</think>Answer", to: reply.currentIndex)
        #expect(reply.finishStreaming())
        #expect(reply.streamingStartedAt == nil)

        reply.addNewVariant()
        reply.setStreaming(true, at: next)
        #expect(reply.streamingStartedAt == next)
        reply.setStreaming(false)
        #expect(reply.streamingStartedAt == nil)
    }
}
