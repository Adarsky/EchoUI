#if DEBUG
import SwiftData
import SwiftUI

struct FolderPagingUITestHost: View {
    private let container: ModelContainer
    private let defaults = UserDefaults(suiteName: "FolderPagingUITests")!

    init() {
        defaults.set(ChatFolder.allFolderID, forKey: "selectedChatFolderID")
        defaults.set(true, forKey: "chatFoldersEnabled")
        let schema = StoreSchema.make()
        container = try! ModelContainer(
            for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]
        )
        for (index, name) in ["Work", "Travel"].enumerated() {
            let bot = BotModel(name: "\(name) assistant", subtitle: "", date: "", avatarSystemName: "person",
                               iconColorName: "blue", isPinned: false, greeting: "Hello")
            let folder = ChatFolder(name: name, sortIndex: index)
            folder.setContains(true, botID: bot.id)
            container.mainContext.insert(bot)
            container.mainContext.insert(folder)
        }
        for index in 1...14 {
            container.mainContext.insert(BotModel(
                name: "Workshop \(index)", subtitle: "", date: "", avatarSystemName: "person",
                iconColorName: "blue", isPinned: false, greeting: "Hello"
            ))
        }
        try! container.mainContext.save()
    }

    var body: some View {
        MainPage()
            .modelContainer(container)
            .defaultAppStorage(defaults)
    }
}
#endif
