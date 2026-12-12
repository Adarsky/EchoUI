import Foundation
import Testing
@testable import FrontendAI

struct TypingIndicatorStateTests {
    @Test(arguments: ["", " ", "\n\t "])
    @MainActor
    func waitsForVisibleResponseWhileStreaming(_ initialText: String) {
        let message = ChatMessageModel(content: initialText, isUser: false)

        #expect(!message.isWaitingForResponse)
        message.setStreaming(true)
        #expect(message.isWaitingForResponse)

        message.appendChunk("Visible reply", to: message.currentIndex)
        #expect(!message.isWaitingForResponse)
    }

    @Test
    @MainActor
    func waitingResumesAfterThinkingUntilVisibleTextArrives() {
        let message = ChatMessageModel(content: "", isUser: false)
        message.setStreaming(true)
        message.appendChunk("<think>Checking the answer", to: message.currentIndex)

        #expect(message.isThinkingInProgress)
        #expect(!message.isWaitingForResponse)

        message.appendChunk("</think>\n ", to: message.currentIndex)
        #expect(!message.isThinkingInProgress)
        #expect(message.isWaitingForResponse)

        message.appendChunk("Answer", to: message.currentIndex)
        #expect(!message.isWaitingForResponse)
    }

    @Test
    @MainActor
    func stoppedFailedAndUserMessagesDoNotWait() {
        let message = ChatMessageModel(content: "", isUser: false)
        message.setStreaming(true)
        message.setStreaming(false)
        #expect(!message.isWaitingForResponse)

        message.setStreaming(true)
        message.setFailure(ChatReplyFailure(kind: .offline, message: "No connection"))
        #expect(!message.isWaitingForResponse)
        message.setStreaming(true)
        #expect(!message.isWaitingForResponse)

        let userMessage = ChatMessageModel(content: "", isUser: true)
        userMessage.setStreaming(true)
        #expect(!userMessage.isWaitingForResponse)
    }

    @Test
    @MainActor
    func cancellingWhitespaceRegenerationKeepsThePreviousReply() {
        let message = ChatMessageModel(content: "Original reply", isUser: false)
        message.addNewVariant()
        message.appendChunk(" \n\t ", to: message.currentIndex)

        #expect(message.discardEmptyCurrentVariant())
        #expect(message.allVariants == ["Original reply"])
        #expect(message.currentIndex == 0)
    }

    @Test
    @MainActor
    func anEmptyFailureCannotBeDiscardedAsAPlaceholder() {
        let message = ChatMessageModel(content: "Original reply", isUser: false)
        message.addNewVariant()
        let failure = ChatReplyFailure(kind: .timedOut, message: "Request timed out")
        message.setFailure(failure)

        #expect(!message.discardEmptyCurrentVariant())
        #expect(message.variantCount == 2)
        #expect(message.failure == failure)
    }

    @Test(arguments: ["", " \n\t "])
    @MainActor
    func activeEmptyResponseIsNeverSaved(_ initialText: String) {
        let message = ChatMessageModel(content: initialText, isUser: false)
        message.setStreaming(true)

        #expect(!message.hasPersistableVariant)
        #expect(message.persistenceValues(includeVariants: true) == nil)
        #expect(!message.isDiscardableEmptyAssistantPlaceholder)
        #expect(message.isStreaming)
        #expect(message.content == initialText)

        message.setStreaming(false)
        #expect(message.isDiscardableEmptyAssistantPlaceholder)
    }

    @Test(arguments: ["<think>Processing", "<think></think>", "<think>Processing</think> \n"])
    @MainActor
    func thinkingWithoutAnAnswerIsTransient(_ raw: String) {
        #expect(!ChatMessageModel.hasVisibleAnswer(in: raw))
        #expect(ChatMessageModel.hasVisibleAnswer(in: "<think>Processing</think>Answer"))
        let reply = ChatMessageModel(content: raw, isUser: false)
        reply.setStreaming(true)
        #expect(reply.hasThinkingContent)
        #expect(!reply.hasPersistableVariant)
        #expect(reply.contentForConversation == nil)
        reply.finalizeThinkingNow()
        reply.setStreaming(false)
        #expect(reply.isDiscardableEmptyAssistantPlaceholder)

        let restored = ChatMessageModel(content: raw, isUser: false,
                                        variants: ["First reply", raw], currentIndex: 1,
                                        restorePersistedFailures: true)
        #expect(restored.allVariants == ["First reply"])
        #expect(restored.contentForConversation == "First reply")
    }

    @Test
    @MainActor
    func savingAnEmptyRegenerationKeepsCompletedVariantsWithoutMutatingTheStream() {
        let message = ChatMessageModel(
            content: "Second reply",
            isUser: false,
            variants: ["First reply", "Second reply"],
            currentIndex: 1
        )
        message.addNewVariant()
        message.appendChunk(" \n", to: message.currentIndex)
        message.setStreaming(true)

        let snapshot = message.persistenceValues(includeVariants: true)

        #expect(message.hasPersistableVariant)
        #expect(snapshot?.text == "Second reply")
        #expect(snapshot?.variants == ["First reply", "Second reply"])
        #expect(snapshot?.currentVariantIndex == 1)
        #expect(message.allVariants == ["First reply", "Second reply", " \n"])
        #expect(message.currentIndex == 2)
        #expect(message.isStreaming)
        #expect(message.isWaitingForResponse)
    }

    @Test
    @MainActor
    func savedSelectionIsRemappedAfterRemovingEmptyAlternatives() {
        let message = ChatMessageModel(
            content: "Selected reply",
            isUser: false,
            variants: ["", "First reply", " \n", "Selected reply", "Last reply"],
            currentIndex: 3
        )

        let snapshot = message.persistenceValues(includeVariants: true)
        let restored = ChatMessageModel(
            content: snapshot?.text ?? "",
            isUser: false,
            variants: snapshot?.variants,
            currentIndex: snapshot?.currentVariantIndex ?? 0,
            restorePersistedFailures: true,
            messageFormatVersion: snapshot?.messageFormatVersion,
            variantFailureData: snapshot?.variantFailureData
        )

        #expect(snapshot?.text == "Selected reply")
        #expect(snapshot?.variants == ["First reply", "Selected reply", "Last reply"])
        #expect(snapshot?.currentVariantIndex == 1)
        #expect(restored.content == "Selected reply")
        #expect(restored.currentIndex == 1)
        #expect(message.currentIndex == 3)
        #expect(message.variantCount == 5)
    }

    @Test
    @MainActor
    func savingAnEmptyRegenerationPreservesFailureAlternatives() {
        let message = ChatMessageModel(content: "Original reply", isUser: false)
        message.addNewVariant()
        let failure = ChatReplyFailure(kind: .offline, message: "No connection")
        message.setFailure(failure)
        message.addNewVariant()
        message.setStreaming(true)

        let snapshot = message.persistenceValues(includeVariants: true)
        let restored = ChatMessageModel(
            content: snapshot?.text ?? "",
            isUser: false,
            variants: snapshot?.variants,
            currentIndex: snapshot?.currentVariantIndex ?? 0,
            restorePersistedFailures: true,
            messageFormatVersion: snapshot?.messageFormatVersion,
            variantFailureData: snapshot?.variantFailureData
        )

        #expect(snapshot?.variants?.count == 2)
        #expect(snapshot?.currentVariantIndex == 1)
        #expect(restored.failure == failure)
        #expect(restored.contentForConversation == "Original reply")
        #expect(restored.variantCount == 2)
    }

    @Test
    @MainActor
    func savingOneCompletedAlternativeProducesASimpleSnapshot() {
        let message = ChatMessageModel(content: "Original reply", isUser: false)
        message.addNewVariant()
        message.setStreaming(true)

        let snapshot = message.persistenceValues(includeVariants: true)

        #expect(snapshot?.text == "Original reply")
        #expect(snapshot?.variants == nil)
        #expect(snapshot?.currentVariantIndex == nil)
    }

    @Test
    @MainActor
    func userWhitespaceIsPreservedByPersistence() {
        let message = ChatMessageModel(content: " \n\t ", isUser: true)

        #expect(message.hasPersistableVariant)
        #expect(message.persistenceValues(includeVariants: false)?.text == " \n\t ")
    }
}
