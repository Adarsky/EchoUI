import Testing
@testable import FrontendAI

struct ChatInteractionTests {
    @Test @MainActor
    func rowIdentityStaysStableWhileStreamingAndChangesWhenTheVariantIsReplaced() {
        let reply = ChatMessageModel(content: "Original", isUser: false)
        let original = ChatMessageRowSnapshot(reply)
        reply.addNewVariant()
        reply.setStreaming(true)
        let replacement = ChatMessageRowSnapshot(reply)
        #expect(original.id != replacement.id)
        reply.appendChunk("A replacement reply", to: reply.currentIndex)
        #expect(ChatMessageRowSnapshot(reply).id == replacement.id)
        reply.finishStreaming()
        #expect(ChatMessageRowSnapshot(reply).id == replacement.id)
        reply.switchVariant(offset: -1)
        #expect(ChatMessageRowSnapshot(reply).id == original.id)
        // Captured identities must not change along with the referenced message.
        #expect(original.id.variantIndex == 0)
        #expect(replacement.id.variantIndex == 1)
    }

    @Test @MainActor
    func greetingsNeverShowResponseControlsEvenAfterEditing() {
        let greeting = ChatMessageModel(content: "Hello", isUser: false, isGreeting: true)
        #expect(!greeting.showsAssistantControls)
        greeting.replaceCurrentVariant(with: "An edited greeting")
        #expect(!greeting.showsAssistantControls)
        greeting.setStreaming(true)
        #expect(!greeting.finishStreaming())
        #expect(!greeting.showsAssistantControls)
        let replyWithSameText = ChatMessageModel(content: "Hello", isUser: false)
        #expect(replyWithSameText.showsAssistantControls)
    }

    @Test @MainActor
    func legacyGreetingRecognitionDoesNotHideOrdinaryOrLaterReplies() {
        let legacy = ChatMessageEntity(text: "Hello", isUser: false, index: 0)
        #expect(legacy.isGreetingMessage(matching: "Hello"))
        let variant = ChatMessageEntity(text: "Alternate", isUser: false, index: 0,
                                        variants: ["Hello", "Alternate"], currentVariantIndex: 1)
        #expect(variant.isGreetingMessage(matching: "Hello"))
        let later = ChatMessageEntity(text: "Hello", isUser: false, index: 2)
        #expect(!later.isGreetingMessage(matching: "Hello"))
        let reply = ChatMessageEntity(text: "A normal answer", isUser: false, index: 0)
        #expect(!reply.isGreetingMessage(matching: "Hello"))
        let markedReply = ChatMessageEntity(text: "Hello", isUser: false, index: 0, isGreeting: false)
        #expect(!markedReply.isGreetingMessage(matching: "Hello"))
        let user = ChatMessageEntity(text: "Hello", isUser: true, index: 0)
        #expect(!user.isGreetingMessage(matching: "Hello"))
    }

    @Test @MainActor
    func controlsWaitForCompletionIncludingThinkingAndRegeneration() {
        let reply = ChatMessageModel(content: "", isUser: false)
        #expect(!reply.showsAssistantControls)
        reply.setStreaming(true)
        reply.appendChunk("<think>Checking", to: 0)
        #expect(!reply.showsAssistantControls)
        reply.appendChunk("</think>Answer", to: 0)
        #expect(!reply.showsAssistantControls)
        #expect(reply.finishStreaming())
        #expect(reply.showsAssistantControls)
        reply.addNewVariant()
        reply.setStreaming(true)
        #expect(reply.variantCount == 2)
        #expect(!reply.showsAssistantControls)
        reply.appendChunk("Another answer", to: 1)
        #expect(!reply.showsAssistantControls)
        reply.setStreaming(false)
        #expect(reply.showsAssistantControls)
    }

    @Test @MainActor
    func stoppedThinkingAndPartialRepliesExposeControlsWithoutCompletionFeedback() {
        for content in ["<think>Still considering", "Part of an answer"] {
            let reply = ChatMessageModel(content: "", isUser: false)
            reply.setStreaming(true)
            reply.appendChunk(content, to: 0)
            reply.finalizeThinkingNow()
            reply.setStreaming(false)
            #expect(reply.showsAssistantControls)
            #expect(!reply.finishStreaming())
        }
    }

    @Test @MainActor
    func completionFeedbackOccursOnlyOnceForEachSuccessfulGeneration() {
        let reply = ChatMessageModel(content: "Answer", isUser: false)
        #expect(!reply.finishStreaming()) // Loaded history must never vibrate.
        reply.setStreaming(true)
        #expect(reply.finishStreaming())
        #expect(!reply.finishStreaming())
        reply.addNewVariant()
        reply.setStreaming(true)
        reply.appendChunk("New answer", to: 1)
        #expect(reply.finishStreaming())
        #expect(!reply.finishStreaming())
    }

    @Test @MainActor
    func emptyFailedAndUserMessagesDoNotSignalSuccessfulCompletion() {
        let empty = ChatMessageModel(content: " \n", isUser: false)
        empty.setStreaming(true)
        #expect(!empty.finishStreaming())
        let user = ChatMessageModel(content: "Hello", isUser: true)
        user.setStreaming(true)
        #expect(!user.finishStreaming())
        #expect(!user.showsAssistantControls)
        let failed = ChatMessageModel(content: "Partial", isUser: false)
        failed.setStreaming(true)
        failed.setFailure(.init(kind: .connectionInterrupted, message: "Interrupted"))
        #expect(!failed.finishStreaming())
        #expect(!failed.showsAssistantControls) // Retry is supplied by the error panel.
        failed.addNewVariant()
        failed.setFailure(.init(kind: .offline, message: "Offline"))
        #expect(failed.showsAssistantControls) // Earlier variants remain accessible.
    }

    @Test
    func scrollingAwayShowsTheButtonAndExplicitResumeRestoresFollowing() {
        var state = ChatAutoScrollState()
        state.update(from: .init(visibleTop: 500, distanceToBottom: 0),
                     to: .init(visibleTop: 300, distanceToBottom: 200),
                     isUserScrolling: true, bottomThreshold: 24)
        #expect(!state.isFollowing)
        #expect(state.showsScrollToBottom)
        // Streaming while reading earlier messages keeps the button visible.
        state.update(from: .init(visibleTop: 300, distanceToBottom: 200),
                     to: .init(visibleTop: 300, distanceToBottom: 400),
                     isUserScrolling: false, bottomThreshold: 24)
        #expect(!state.isFollowing)
        #expect(state.showsScrollToBottom)
        state.resumeFollowing()
        #expect(state.isFollowing)
        #expect(!state.showsScrollToBottom)
    }

    @Test
    func reboundingAtTheBottomKeepsFollowingWhenTheKeyboardOpens() {
        var state = ChatAutoScrollState()
        state.update(from: .init(visibleTop: 530, distanceToBottom: 0),
                     to: .init(visibleTop: 500, distanceToBottom: 0),
                     isUserScrolling: true, bottomThreshold: 24)
        state.update(from: .init(visibleTop: 500, distanceToBottom: 0),
                     to: .init(visibleTop: 500, distanceToBottom: 280),
                     isUserScrolling: false, bottomThreshold: 24)
        #expect(state.isFollowing)
        #expect(!state.showsScrollToBottom)
    }

    @Test
    func scrollButtonDoesNotFlickerOrAppearDuringAutomaticScrolling() {
        var state = ChatAutoScrollState()
        state.update(from: .init(visibleTop: 500, distanceToBottom: 0),
                     to: .init(visibleTop: 500, distanceToBottom: 100),
                     isUserScrolling: false, bottomThreshold: 24)
        #expect(!state.showsScrollToBottom)
        state.update(from: .init(visibleTop: 500, distanceToBottom: 0),
                     to: .init(visibleTop: 430, distanceToBottom: 70),
                     isUserScrolling: true, bottomThreshold: 24)
        #expect(state.showsScrollToBottom)
        state.update(from: .init(visibleTop: 430, distanceToBottom: 70),
                     to: .init(visibleTop: 440, distanceToBottom: 60),
                     isUserScrolling: true, bottomThreshold: 24)
        #expect(state.showsScrollToBottom)
        state.update(from: .init(visibleTop: 440, distanceToBottom: 60),
                     to: .init(visibleTop: 490, distanceToBottom: 10),
                     isUserScrolling: true, bottomThreshold: 24)
        #expect(!state.showsScrollToBottom)
        #expect(state.isFollowing)
    }
}
