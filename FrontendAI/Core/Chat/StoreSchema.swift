import SwiftData

enum StoreSchema {
    static func make() -> Schema {
        Schema([BotModel.self, APIServer.self, ChatHistory.self, ChatFolder.self,
                ChatMessageEntity.self, PersonaModel.self])
    }
}
