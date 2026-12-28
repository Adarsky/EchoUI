#if DEBUG
import SwiftData
import SwiftUI

struct PersonasUITestHost: View {
    private let container: ModelContainer
    @StateObject private var apiManager = APIManager()
    @State private var personaManager: PersonaManager

    init() {
        let container = StoreSchema.previewContainer()
        container.mainContext.insert(PersonaModel(
            name: "Writer",
            systemPrompt: "Write clearly and concisely.",
            avatarSystemName: "person.crop.circle.fill",
            iconColorName: "blue"
        ))
        for (name, prompt) in [("Study Partner", "Explain new concepts with simple examples."),
                               ("Travel Guide", "Find local favorites and quiet places to explore.")] {
            container.mainContext.insert(PersonaModel(
                name: name, systemPrompt: prompt, avatarSystemName: "person.fill", iconColorName: "blue"
            ))
        }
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
