import Foundation
import SwiftData
import Testing
@testable import FrontendAI

struct ChatBranchingTests {
    @Test @MainActor
    func branchingThroughAssistantCopiesTheInclusivePrefixWithFreshIDs() throws {
        let (container, bot) = try makeContainerAndBot()
        let context = container.mainContext
        let personaID = UUID()
        let greeting = ChatMessageEntity(text: "Hello", isUser: false, index: 0, isGreeting: true)
        let prompt = ChatMessageEntity(text: "First question", isUser: true, index: 1)
        let selectedReply = ChatMessageEntity(
            text: "Second version",
            isUser: false,
            index: 2,
            variants: ["First version", "Second version"],
            currentVariantIndex: 1
        )
        let laterPrompt = ChatMessageEntity(text: "Later question", isUser: true, index: 3)
        let parent = ChatHistory(
            messages: [laterPrompt, selectedReply, greeting, prompt],
            bot: bot,
            personaID: personaID,
            hasPersonaOverride: true
        )
        context.insert(parent)
        try context.save()

        let branch = try #require(
            ChatHistoryPersistence.createBranch(
                from: parent,
                throughMessageID: selectedReply.id,
                context: context
            )
        )
        try context.save()

        let copiedMessages = branch.messages.sorted { $0.index < $1.index }
        #expect(copiedMessages.map(\.text) == ["Hello", "First question", "Second version"])
        #expect(copiedMessages.first?.isGreeting == true)
        #expect(copiedMessages.last?.variants == ["First version", "Second version"])
        #expect(copiedMessages.last?.currentVariantIndex == 1)
        #expect(branch.parentHistoryID == parent.historyID)
        #expect(branch.branchPointMessageID == copiedMessages.last?.id)
        #expect(branch.branchedAt == branch.date)
        let marker = try #require(ChatBranchMarker(history: branch))
        #expect(marker.afterMessageID == copiedMessages.last?.id)
        #expect(marker.date == branch.branchedAt)
        #expect(ChatBranchMarker(history: parent) == nil)
        #expect(branch.personaID == personaID)
        #expect(branch.hasPersonaOverride)

        let parentMessageIDs = Set(parent.messages.map(\.id))
        let branchMessageIDs = Set(branch.messages.map(\.id))
        #expect(parentMessageIDs.isDisjoint(with: branchMessageIDs))
        #expect(parent.selectionIdentifier != branch.selectionIdentifier)
        #expect(try context.fetchCount(FetchDescriptor<ChatHistory>()) == 2)
    }

    @Test @MainActor
    func userMessagesCannotCreateBranchesButGreetingCan() throws {
        let (container, bot) = try makeContainerAndBot()
        let context = container.mainContext
        let greeting = ChatMessageEntity(text: "Hello", isUser: false, index: 0)
        let prompt = ChatMessageEntity(text: "Question", isUser: true, index: 1)
        let parent = ChatHistory(messages: [greeting, prompt], bot: bot)
        context.insert(parent)
        try context.save()

        let rejectedBranch = ChatHistoryPersistence.createBranch(
            from: parent,
            throughMessageID: prompt.id,
            context: context
        )
        #expect(rejectedBranch == nil)
        #expect(try context.fetchCount(FetchDescriptor<ChatHistory>()) == 1)

        let greetingBranch = try #require(
            ChatHistoryPersistence.createBranch(
                from: parent,
                throughMessageID: greeting.id,
                context: context
            )
        )
        #expect(greetingBranch.messages.count == 1)
        #expect(greetingBranch.messages.first?.text == "Hello")
    }

    @Test @MainActor
    func deletingParentPromotesItsBranchesToRoots() throws {
        let (container, bot) = try makeContainerAndBot()
        let context = container.mainContext
        let greeting = ChatMessageEntity(text: "Hello", isUser: false, index: 0)
        let parent = ChatHistory(messages: [greeting], bot: bot)
        context.insert(parent)
        try context.save()

        let branch = try #require(
            ChatHistoryPersistence.createBranch(
                from: parent,
                throughMessageID: greeting.id,
                context: context
            )
        )
        try context.save()

        try ChatHistoryPersistence.delete([parent], context: context)
        try context.save()

        #expect(branch.parentHistoryID == nil)
        #expect(branch.branchedAt == nil)
        #expect(branch.branchPointMessageID == nil)
        #expect(ChatBranchMarker(history: branch) == nil)
        #expect(try context.fetchCount(FetchDescriptor<ChatHistory>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<ChatMessageEntity>()) == 1)
    }

    @Test @MainActor
    func batchDeletionOnlyDetachesSurvivingChildren() throws {
        let (container, bot) = try makeContainerAndBot()
        let context = container.mainContext
        func insert(parent: ChatHistory? = nil) -> ChatHistory {
            let message = ChatMessageEntity(text: "Hello", isUser: false, index: 0)
            let history = ChatHistory(parentHistoryID: parent?.historyID, branchedAt: parent?.date,
                                      branchPointMessageID: parent == nil ? nil : message.id, messages: [message], bot: bot)
            context.insert(history)
            return history
        }
        let root = insert()
        let branch = insert(parent: root)
        let retained = insert(parent: branch)
        let nested = insert(parent: retained)
        try context.save()
        try ChatHistoryPersistence.delete([root, branch], context: context)
        try context.save()
        #expect(retained.parentHistoryID == nil)
        #expect(retained.branchedAt == nil)
        #expect(retained.branchPointMessageID == nil)
        #expect(nested.parentHistoryID == retained.historyID)
        #expect(try context.fetchCount(FetchDescriptor<ChatMessageEntity>()) == 2)
    }

    @MainActor
    private func makeBranch() throws -> (ModelContainer, BotModel, ChatHistory, ChatHistory) {
        let (container, bot) = try makeContainerAndBot()
        let context = container.mainContext
        let reply = ChatMessageEntity(text: "Fork here", isUser: false, index: 0)
        let parent = ChatHistory(messages: [reply], bot: bot)
        context.insert(parent)
        let branch = try #require(ChatHistoryPersistence.createBranch(
            from: parent, throughMessageID: reply.id, context: context
        ))
        return (container, bot, parent, branch)
    }

    @Test @MainActor
    func branchMarkerSurvivesContinuingAndReopening() throws {
        let (container, bot, parent, branch) = try makeBranch()
        let context = container.mainContext
        let originalDate = Date(timeIntervalSince1970: 1_700_000_000)
        branch.branchedAt = originalDate
        let copiedReply = try #require(branch.messages.first)
        _ = try ChatHistoryWriter.save(
            messages: [ChatMessageModel(id: copiedReply.id, content: copiedReply.text, isUser: false),
                       ChatMessageModel(content: "Continue the branch", isUser: true)],
            history: branch, bot: bot, personaID: nil, hasPersonaOverride: false, context: context
        )

        let reopened = try #require(try ModelContext(container).fetch(FetchDescriptor<ChatHistory>())
            .first(where: { $0.historyID == branch.historyID }))
        let marker = try #require(ChatBranchMarker(history: reopened))
        #expect(marker.date == originalDate)
        #expect(marker.date != reopened.date)
        #expect(marker.afterMessageID == copiedReply.id)
        #expect(reopened.messages.count == 2)
        #expect(parent.messages.map(\.text) == ["Fork here"])
    }

    @Test @MainActor
    func deletingCopiedMessagesKeepsTheDividerBeforeBranchOnlyMessages() throws {
        let (container, bot) = try makeContainerAndBot()
        let context = container.mainContext
        let greeting = ChatMessageEntity(text: "Hello", isUser: false, index: 0)
        let reply = ChatMessageEntity(text: "Fork here", isUser: false, index: 1)
        let parent = ChatHistory(messages: [greeting, reply], bot: bot)
        context.insert(parent)
        let branch = try #require(ChatHistoryPersistence.createBranch(
            from: parent, throughMessageID: reply.id, context: context
        ))
        try context.save()
        let copiedGreeting = try #require(branch.messages.first(where: { $0.index == 0 }))
        let continuation = ChatMessageModel(content: "Only in this branch", isUser: true)
        _ = try ChatHistoryWriter.save(
            messages: [ChatMessageModel(id: copiedGreeting.id, content: "Hello", isUser: false), continuation],
            history: branch, bot: bot, personaID: nil, hasPersonaOverride: false, context: context
        )
        #expect(branch.branchPointMessageID == copiedGreeting.id)

        _ = try ChatHistoryWriter.save(
            messages: [continuation], history: branch, bot: bot, personaID: nil,
            hasPersonaOverride: false, context: context
        )
        let marker = try #require(ChatBranchMarker(history: branch))
        #expect(marker.afterMessageID == nil)
        #expect(branch.messages.map(\.text) == ["Only in this branch"])
    }

    @Test @MainActor
    func failedSaveRestoresTheBranchPoint() throws {
        let (container, bot) = try makeContainerAndBot()
        let context = container.mainContext
        let reply = ChatMessageEntity(text: "Keep the fork", isUser: false, index: 0)
        let parent = ChatHistory(messages: [reply], bot: bot)
        context.insert(parent)
        let branch = try #require(ChatHistoryPersistence.createBranch(
            from: parent, throughMessageID: reply.id, context: context
        ))
        try context.save()
        let originalPoint = branch.branchPointMessageID
        let originalDate = branch.branchedAt

        #expect(throws: CocoaError.self) {
            _ = try ChatHistoryWriter.save(
                messages: [], history: branch, bot: bot, personaID: nil, hasPersonaOverride: false,
                context: context, saveContext: { _ in throw CocoaError(.fileWriteOutOfSpace) }
            )
        }
        #expect(branch.branchPointMessageID == originalPoint)
        #expect(branch.branchedAt == originalDate)
        #expect(branch.messages.count == 1)
        try context.save()
        let reopened = try #require(try ModelContext(container).fetch(FetchDescriptor<ChatHistory>())
            .first(where: { $0.historyID == branch.historyID }))
        #expect(reopened.branchPointMessageID == originalPoint)
    }

    @Test @MainActor
    func nestedBranchHasItsOwnForkAndImmediateParent() throws {
        let (container, _, _, branch) = try makeBranch()
        let context = container.mainContext
        let copiedReply = try #require(branch.messages.first)
        let nested = try #require(ChatHistoryPersistence.createBranch(
            from: branch, throughMessageID: copiedReply.id, context: context
        ))
        #expect(nested.parentHistoryID == branch.historyID)
        #expect(nested.branchPointMessageID == nested.messages.first?.id)
        #expect(nested.branchPointMessageID != branch.branchPointMessageID)
        #expect(nested.branchedAt != nil)
    }

    @Test @MainActor
    func legacyBranchKeepsItsOriginAndFreezesTheFallbackDateOnSave() throws {
        let (container, bot) = try makeContainerAndBot()
        let context = container.mainContext
        let originalDate = Date(timeIntervalSince1970: 1_700_000_000)
        let branch = ChatHistory(parentHistoryID: UUID(), messages: [], date: originalDate, bot: bot)
        context.insert(branch)
        let marker = try #require(ChatBranchMarker(history: branch))
        #expect(marker.afterMessageID == nil)
        #expect(marker.date == originalDate)
        _ = try ChatHistoryWriter.save(
            messages: [ChatMessageModel(content: "Continue", isUser: true)],
            history: branch, bot: bot, personaID: nil, hasPersonaOverride: false, context: context
        )
        #expect(branch.branchedAt == originalDate)
        #expect(ChatBranchMarker(history: branch)?.date == originalDate)
    }

    @MainActor
    private func makeContainerAndBot() throws -> (ModelContainer, BotModel) {
        let schema = Schema([BotModel.self, ChatHistory.self, ChatMessageEntity.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let bot = BotModel(
            name: "Branching",
            subtitle: "Tests",
            date: "Today",
            avatarSystemName: "bubble.left",
            iconColorName: "blue",
            isPinned: false,
            greeting: "Hello"
        )
        container.mainContext.insert(bot)
        return (container, bot)
    }
}
