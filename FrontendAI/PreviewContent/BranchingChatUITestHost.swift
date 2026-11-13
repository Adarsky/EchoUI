#if DEBUG
import SwiftData
import SwiftUI

struct BranchingChatUITestHost: View {
    private let container: ModelContainer
    private let bot: Bot
    @StateObject private var apiManager = APIManager()
    @State private var personaManager = PersonaManager()

    init() {
        let schema = Schema([
            BotModel.self, APIServer.self, PersonaModel.self,
            ChatHistory.self, ChatMessageEntity.self, ChatFolder.self
        ])
        let container = try! ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]
        )
        let bot = BotModel(
            name: "Branch preview", subtitle: "", date: "Today", avatarSystemName: "bubble.left",
            iconColorName: "blue", isPinned: false, greeting: "Welcome to the chat."
        )
        container.mainContext.insert(bot)
        let fork = ChatMessageEntity(text: "The road splits here.", isUser: false, index: 2)
        let parent = ChatHistory(messages: [
            ChatMessageEntity(text: bot.greeting, isUser: false, index: 0, isGreeting: true),
            ChatMessageEntity(text: "Take the left path.", isUser: true, index: 1),
            fork,
            ChatMessageEntity(text: "Only in the original chat.", isUser: true, index: 3)
        ], bot: bot)
        container.mainContext.insert(parent)
        var selected = parent
        if ProcessInfo.processInfo.arguments.contains("--chat-existing-branch") {
            let branch = ChatHistoryPersistence.createBranch(
                from: parent, throughMessageID: fork.id, context: container.mainContext
            )!
            branch.messages.append(ChatMessageEntity(text: "Only in this branch.", isUser: true, index: 3))
            selected = branch
        }
        try! container.mainContext.save()
        UserDefaults.standard.set(selected.selectionIdentifier,
                                  forKey: "lastOpenedChatHistory.\(bot.id.uuidString.lowercased())")
        self.container = container
        self.bot = bot.asBot()
    }

    var body: some View {
        NavigationStack {
            ChatView(bot: bot)
        }
        .modelContainer(container)
        .environmentObject(apiManager)
        .environment(personaManager)
    }
}
#endif
