import Foundation
import SwiftData

enum PersonaOrganization {
    static func roots(in personas: [PersonaModel]) -> [PersonaModel] {
        let ids = Set(personas.map(\.id))
        return sorted(personas.filter { persona in
            guard let parentID = persona.parentPersonaID else { return true }
            return parentID == persona.id || !ids.contains(parentID)
        })
    }

    static func children(of parentID: UUID, in personas: [PersonaModel]) -> [PersonaModel] {
        sorted(personas.filter { $0.parentPersonaID == parentID && $0.id != parentID })
    }

    static func fork(
        of source: PersonaModel,
        name: String,
        systemPrompt: String,
        avatarData: Data?
    ) -> PersonaModel {
        PersonaModel(
            name: name,
            systemPrompt: systemPrompt,
            avatarSystemName: source.avatarSystemName,
            iconColorName: source.iconColorName,
            avatarData: avatarData,
            parentPersonaID: source.id
        )
    }

    @MainActor
    static func delete(_ persona: PersonaModel, from personas: [PersonaModel], in context: ModelContext) throws {
        for child in children(of: persona.id, in: personas) {
            child.parentPersonaID = persona.parentPersonaID
        }
        context.delete(persona)
        try context.save()
    }

    private static func sorted(_ personas: [PersonaModel]) -> [PersonaModel] {
        personas.sorted {
            let comparison = $0.name.localizedStandardCompare($1.name)
            return comparison == .orderedSame
                ? $0.id.uuidString < $1.id.uuidString
                : comparison == .orderedAscending
        }
    }
}
