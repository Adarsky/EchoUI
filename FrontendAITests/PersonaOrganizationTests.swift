import Foundation
import SwiftData
import Testing
@testable import FrontendAI

@MainActor
struct PersonaOrganizationTests {
    @Test func forkingKeepsTheSourceAndPersistsTheBranch() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let source = makePersona("Writer", prompt: "Write clearly")
        source.avatarData = Data([1, 2, 3])
        context.insert(source)

        let fork = PersonaOrganization.fork(
            of: source,
            name: "Writer for stories",
            systemPrompt: "Write vivid stories",
            avatarData: source.avatarData
        )
        context.insert(fork)
        try context.save()

        let saved = try ModelContext(container).fetch(FetchDescriptor<PersonaModel>())
        let savedSource = try #require(saved.first { $0.id == source.id })
        let savedFork = try #require(saved.first { $0.id == fork.id })
        #expect(savedSource.systemPrompt == "Write clearly")
        #expect(savedFork.systemPrompt == "Write vivid stories")
        #expect(savedFork.parentPersonaID == savedSource.id)
        #expect(savedFork.avatarData == savedSource.avatarData)
        #expect(PersonaOrganization.rows(in: saved, expanded: []).map(\.id) == [savedSource.id])
        let expanded = PersonaOrganization.rows(in: saved, expanded: [savedSource.id])
        #expect(expanded.map(\.id) == [savedSource.id, savedFork.id])
        #expect(expanded.map(\.depth) == [0, 1])
        #expect(expanded.map(\.childCount) == [1, 0])
    }

    @Test func deletingParentPromotesItsForks() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let root = makePersona("Root", prompt: "Root prompt")
        let child = PersonaOrganization.fork(of: root, name: "Child", systemPrompt: "Child prompt", avatarData: nil)
        let grandchild = PersonaOrganization.fork(of: child, name: "Grandchild", systemPrompt: "More", avatarData: nil)
        [root, child, grandchild].forEach(context.insert)
        try context.save()

        try PersonaOrganization.delete(child, from: [root, child, grandchild], in: context)

        let saved = try ModelContext(container).fetch(FetchDescriptor<PersonaModel>())
        #expect(saved.count == 2)
        #expect(try #require(saved.first { $0.id == grandchild.id }).parentPersonaID == root.id)
        #expect(PersonaOrganization.children(of: root.id, in: saved).map(\.id) == [grandchild.id])
    }

    private func makeContainer() throws -> ModelContainer {
        let schema = Schema([PersonaModel.self])
        return try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]
        )
    }

    private func makePersona(_ name: String, prompt: String) -> PersonaModel {
        PersonaModel(
            name: name,
            systemPrompt: prompt,
            avatarSystemName: "person.crop.circle.fill",
            iconColorName: "blue"
        )
    }
}
