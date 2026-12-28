#if DEBUG
import SwiftData
import SwiftUI

struct ChatArchiveUITestHost: View {
    private let container: ModelContainer
    private let defaults = UserDefaults(suiteName: "ChatArchiveUITests")!

    init() {
        defaults.set(ChatFolder.allFolderID, forKey: "selectedChatFolderID")
        defaults.set(true, forKey: "chatFoldersEnabled")

        let schema = StoreSchema.make()
        container = try! ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]
        )

        let activeChat = Self.makeChat("Project planner", isPinned: true)
        let archivedProjectChat = Self.makeChat("Previous project")
        archivedProjectChat.isArchived = true
        let archivedGeneralChat = Self.makeChat("Old conversation")
        archivedGeneralChat.isArchived = true

        let folder = ChatFolder(name: "Projects")
        folder.setContains(true, botID: activeChat.id)
        folder.setContains(true, botID: archivedProjectChat.id)

        let context = container.mainContext
        context.insert(folder)
        context.insert(activeChat)
        context.insert(archivedProjectChat)
        context.insert(archivedGeneralChat)
        if ProcessInfo.processInfo.arguments.contains("--chat-archive-long-list") {
            for index in 1...24 {
                context.insert(Self.makeChat("Conversation \(index)"))
            }
        }
        for name in ["Reading club", "Release checklist", "Weekend ideas", "Yearly review"] {
            let chat = Self.makeChat(name)
            chat.isArchived = true
            context.insert(chat)
        }
        try! context.save()
    }

    var body: some View {
        MainPage()
            .modelContainer(container)
            .defaultAppStorage(defaults)
    }

    private static func makeChat(_ name: String, isPinned: Bool = false) -> BotModel {
        BotModel(
            name: name,
            subtitle: "",
            date: "",
            avatarSystemName: "person.circle.fill",
            iconColorName: "blue",
            isPinned: isPinned,
            greeting: "Hello"
        )
    }
}
#endif
