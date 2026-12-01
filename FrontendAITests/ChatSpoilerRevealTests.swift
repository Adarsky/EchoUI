import Testing
@testable import FrontendAI

struct ChatSpoilerRevealTests {
    @Test @MainActor
    func revealingBelongsToTheCurrentVariantUntilItIsEdited() {
        let reply = ChatMessageModel(content: "<spoiler>one</spoiler>", isUser: false)
        reply.revealSpoiler(0)
        reply.addNewVariant()
        reply.appendChunk("<spoiler>two</spoiler>", to: reply.currentIndex)
        #expect(reply.revealedSpoilers.isEmpty)
        reply.switchVariant(offset: -1)
        #expect(reply.revealedSpoilers == [0])
        reply.replaceCurrentVariant(with: "<spoiler>edited</spoiler>")
        #expect(reply.revealedSpoilers.isEmpty)
        #expect(reply.contentForConversation == "<spoiler>edited</spoiler>")
    }
}
