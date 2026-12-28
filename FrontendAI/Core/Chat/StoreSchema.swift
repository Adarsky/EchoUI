import SwiftData

enum StoreSchema {
    static func make() -> Schema {
        Schema([BotModel.self, APIServer.self, ChatHistory.self, ChatFolder.self,
                ChatMessageEntity.self, ChatMediaBlob.self, PersonaModel.self])
    }

    static func previewContainer() -> ModelContainer {
        let schema = make()
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try! ModelContainer(for: schema, configurations: [configuration])
    }
}
