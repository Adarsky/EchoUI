import Foundation
import SwiftData

@Model
class PersonaModel: Identifiable {
    var id: UUID
    var name: String
    var systemPrompt: String
    var avatarSystemName: String
    var iconColorName: String
    var avatarData: Data?
    var parentPersonaID: UUID? = nil

    init(
        id: UUID = UUID(),
        name: String,
        systemPrompt: String,
        avatarSystemName: String,
        iconColorName: String,
        avatarData: Data? = nil,
        parentPersonaID: UUID? = nil
    ) {
        self.id = id
        self.name = name
        self.systemPrompt = systemPrompt
        self.avatarSystemName = avatarSystemName
        self.iconColorName = iconColorName
        self.avatarData = avatarData
        self.parentPersonaID = parentPersonaID
    }
}
