#if DEBUG
import SwiftData
import SwiftUI

/// Keep the in-memory store and all its models alive across navigation and scene changes.
@MainActor
private final class CharacterProfileFixture: ObservableObject {
    let container: ModelContainer
    let bot: BotModel
    let apiManager: APIManager
    let personaManager: PersonaManager

    init() {
        let container = StoreSchema.previewContainer()
        let bot = BotModel(
            name: "Luna", subtitle: "A friendly guide", date: "Today",
            avatarSystemName: "moon.stars.fill", iconColorName: "purple",
            isPinned: false, greeting: "Hello from Luna."
        )
        container.mainContext.insert(bot)
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--profile-avatars") {
            var photos = CharacterAvatars(current: nil)
            for (symbol, tint) in [("sun.max.fill", Color.orange), ("moon.stars.fill", .indigo)] {
                let picture = Image(systemName: symbol)
                    .font(.system(size: 152))
                    .foregroundStyle(.white)
                    .frame(width: 512, height: 512)
                    .background(tint.gradient)
                photos.select(ImageRenderer(content: picture).uiImage!.pngData()!)
            }
            let harbor = Color.clear.frame(width: 512, height: 512)
                .overlay(alignment: .trailing) { Image(.momentHarbor).resizable().scaledToFill() }
                .clipped()
            photos.select(ImageRenderer(content: harbor).uiImage!.pngData()!)
            try! photos.apply(to: bot)
        }
        #endif
        let server: APIServer
        if ProcessInfo.processInfo.arguments.contains("--profile-openrouter") {
            server = APIServer(
                name: "OpenRouter", baseURL: "https://openrouter.ai",
                selectedModel: "deepseek/deepseek-v4-pro-0813",
                availableModels: ["sample/old-snapshot"],
                type: .openrouter, connectionStatus: .online, thinkingEffort: .medium
            )
        } else {
            server = APIServer(
                name: "Preview API", baseURL: "https://example.invalid",
                selectedModel: "Preview model", availableModels: ["Preview model", "Limited", "Fixed"],
                type: .openai, connectionStatus: .online
            )
        }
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
        if ProcessInfo.processInfo.arguments.contains("--history-markdown") {
            container.mainContext.insert(ChatHistory(messages: [
                ChatMessageEntity(text: "Plan a **weekend** in Rome", isUser: true, index: 0),
                ChatMessageEntity(text: "Start at the **Pantheon**, then walk to *Piazza Navona*.", isUser: false, index: 1)
            ], date: Date().addingTimeInterval(-7200), bot: bot))
        }
        try! container.mainContext.save()
        let suite = "CharacterProfileUITests"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        var refreshCount = 0
        let apiManager = APIManager(defaults: defaults, fetchProperties: { _, model in
            switch model {
            case "Limited": ModelCapabilities(levels: ["low", "high"], contextLength: 64)
            case "Fixed": ModelCapabilities(levels: [], contextLength: 128)
            default: ModelCapabilities(contextLength: 32)
            }
        }) { _ in
            refreshCount += 1
            let model = try JSONDecoder().decode(OpenRouterModel.self, from: Data("""
            {"id":"deepseek/deepseek-v4-pro-0813","context_length":32,
             "reasoning":{"mandatory":true,"supported_efforts":["high","medium","low"]}}
            """.utf8))
            return [model, OpenRouterModel(id: "sample/release-\(refreshCount)", name: "Sample Release")]
        }
        apiManager.selectedServer = server
        let personaManager = PersonaManager(defaults: defaults)
        personaManager.selectPersona(alex)
        self.container = container
        self.bot = bot
        self.apiManager = apiManager
        self.personaManager = personaManager
    }
}

struct CharacterProfileUITestHost: View {
    @StateObject private var fixture = CharacterProfileFixture()
    @State private var saveCount = 0

    var body: some View {
        Group {
            if ProcessInfo.processInfo.arguments.contains("--profile-server-editor") {
                CreateAPIServerView(editingServer: fixture.apiManager.selectedServer)
            } else {
                NavigationStack {
                    ChatView(bot: fixture.bot)
                }
            }
        }
        .modelContainer(fixture.container)
        .environmentObject(fixture.apiManager)
        .environment(fixture.personaManager)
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
