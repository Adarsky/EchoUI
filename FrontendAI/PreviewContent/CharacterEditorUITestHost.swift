#if DEBUG
import SwiftData
import SwiftUI

struct CharacterEditorUITestHost: View {
    static let longDescription = String(repeating: "A thoughtful creative partner.\n", count: 650)
        + "End of description."

    private let container: ModelContainer
    private let bot: BotModel

    init() {
        let container = try! ModelContainer(
            for: BotModel.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let bot = BotModel(
            name: "Luna", subtitle: Self.longDescription, date: "Today",
            avatarSystemName: "moon.stars.fill", iconColorName: "purple",
            isPinned: false, greeting: "Hello from Luna."
        )
        container.mainContext.insert(bot)
        try! container.mainContext.save()
        self.container = container
        self.bot = bot
    }

    var body: some View {
        NavigationStack {
            CharacterEditorView(bot: bot)
        }
        .modelContainer(container)
    }
}
#endif
