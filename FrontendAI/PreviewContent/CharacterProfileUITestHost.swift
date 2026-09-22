#if DEBUG
import SwiftData
import SwiftUI

/// Exercises the production chat/profile navigation with isolated local data.
struct CharacterProfileUITestHost: View {
    private let container: ModelContainer
    private let bot: Bot
    @StateObject private var apiManager: APIManager
    @State private var personaManager: PersonaManager
    @State private var saveCount = 0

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
            name: "Luna", subtitle: "A friendly guide", date: "Today",
            avatarSystemName: "moon.stars.fill", iconColorName: "purple",
            isPinned: false, greeting: "Hello from Luna."
        )
        container.mainContext.insert(bot)
        let server = APIServer(
            name: "Preview API", baseURL: "https://example.invalid",
            selectedModel: "Preview model", availableModels: ["Preview model"],
            type: .openai, connectionStatus: .online
        )
        container.mainContext.insert(server)
        let alex = PersonaModel(
            name: "Alex", systemPrompt: "Curious traveler", avatarSystemName: "person.fill",
            iconColorName: "blue",
            avatarData: UIImage(systemName: "person.crop.square.fill")?
                .withTintColor(.systemBlue, renderingMode: .alwaysOriginal).pngData()
        )
        let robin = PersonaModel(
            name: "Robin", systemPrompt: "Thoughtful reader", avatarSystemName: "book.fill",
            iconColorName: "orange"
        )
        container.mainContext.insert(alex)
        container.mainContext.insert(robin)
        for (index, text) in ["An earlier conversation.", "The latest conversation."].enumerated() {
            container.mainContext.insert(ChatHistory(
                messages: [ChatMessageEntity(text: text, isUser: false, index: 0)],
                date: Date().addingTimeInterval(Double(index - 1) * 3600), bot: bot
            ))
        }
        try! container.mainContext.save()
        let apiManager = APIManager()
        apiManager.selectedServer = server
        let defaults = UserDefaults(suiteName: "CharacterProfileUITests")!
        let personaManager = PersonaManager(defaults: defaults)
        personaManager.selectPersona(alex)
        self.container = container
        self.bot = bot.asBot()
        _apiManager = StateObject(wrappedValue: apiManager)
        _personaManager = State(initialValue: personaManager)
    }

    var body: some View {
        NavigationStack {
            ChatView(bot: bot)
        }
        .modelContainer(container)
        .environmentObject(apiManager)
        .environment(personaManager)
        .overlay(alignment: .bottom) {
            if ProcessInfo.processInfo.arguments.contains("--count-profile-saves") {
                Text("\(saveCount)")
                    .accessibilityIdentifier("character.settings-save-count")
                    .padding(4)
                    .background(.background)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in
            if ProcessInfo.processInfo.arguments.contains("--count-profile-saves") {
                saveCount += 1
            }
        }
    }
}
#endif
