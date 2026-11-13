#if DEBUG
import SwiftData
import SwiftUI

struct PersonasUITestHost: View {
    private let container: ModelContainer
    @StateObject private var apiManager = APIManager()
    @State private var personaManager: PersonaManager

    init() {
        let schema = Schema([
            BotModel.self, APIServer.self, PersonaModel.self,
            ChatHistory.self, ChatMessageEntity.self, ChatFolder.self
        ])
        let container = try! ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]
        )
        container.mainContext.insert(PersonaModel(
            name: "Writer",
            systemPrompt: "Write clearly and concisely.",
            avatarSystemName: "person.crop.circle.fill",
            iconColorName: "blue"
        ))
        try! container.mainContext.save()

        let manager = PersonaManager(defaults: UserDefaults(suiteName: "PersonasUITests")!)
        manager.selectPersona(nil)
        self.container = container
        _personaManager = State(initialValue: manager)
    }

    var body: some View {
        MainPage()
            .modelContainer(container)
            .environmentObject(apiManager)
            .environment(personaManager)
    }
}
#endif
