import Foundation
import SwiftData
import Testing
@testable import FrontendAI

@MainActor
struct CharacterAvatarTests {
    private let first = Data([1, 2, 3])
    private let second = Data([4, 5, 6])
    private let third = Data([7, 8, 9])

    @Test func switchingPhotoRestoresWithoutDuplicatesAndDeletingMainPromotesPrevious() {
        var gallery = CharacterAvatars(current: first)
        gallery.select(second)
        gallery.select(third)
        gallery.select(third)
        #expect(gallery.photos == [third, second, first])
        gallery.select(first)
        #expect(gallery.photos == [first, third, second])
        gallery.remove(at: 1)
        #expect(gallery.photos == [first, second])
        gallery.remove(at: 0)
        #expect(gallery.photos == [second])
        gallery.remove(at: 0)
        #expect(gallery.photos.isEmpty)
    }

    @Test func editingOnlyArchivesWhenTheNewPhotoIsSaved() throws {
        let container = StoreSchema.previewContainer()
        let context = container.mainContext
        let bot = BotModel(name: "Mira", subtitle: "Guide", date: "", avatarSystemName: "moon",
                           iconColorName: "purple", isPinned: false, avatarData: first, greeting: "")
        context.insert(bot)
        try context.save()
        var draft = CharacterDraft(bot: bot)
        draft.avatarData = second
        #expect(bot.avatarHistoryData == nil)
        try draft.save(in: context, editing: bot)
        let archive = bot.avatarHistoryData
        #expect(try CharacterAvatars(bot: bot).photos == [second, first])
        draft.name = "Luna"
        try draft.save(in: context, editing: bot)
        #expect(bot.avatarHistoryData == archive)
        draft.avatarData = first
        try draft.save(in: context, editing: bot)
        #expect(try CharacterAvatars(bot: bot).photos == [first, second])

        bot.avatarHistoryData = Data([0xFF])
        draft.avatarData = third
        #expect(throws: (any Error).self) { try draft.save(in: context, editing: bot) }
        #expect(bot.avatarData == first)
        #expect(bot.avatarHistoryData == Data([0xFF]))
    }

    @Test func singlePhotoStoreMigratesAndHistorySurvivesReopening() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("Avatars.store")
        func open(_ schema: Schema) throws -> ModelContainer {
            let config = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
            return try ModelContainer(for: schema, configurations: [config])
        }
        let id = UUID()
        try autoreleasepool {
            let old = try open(Schema([BeforeAvatars.BotModel.self]))
            old.mainContext.insert(BeforeAvatars.BotModel(id: id, avatarData: first))
            try old.mainContext.save()
        }
        func edit(_ body: (BotModel, ModelContext) throws -> Void) throws {
            try autoreleasepool {
                let current = try open(Schema([BotModel.self]))
                let bot = try #require(current.mainContext.fetch(FetchDescriptor<BotModel>()).first)
                #expect(bot.id == id)
                try body(bot, current.mainContext)
            }
        }
        try edit { bot, context in
            #expect(bot.avatarData == first && bot.avatarHistoryData == nil)
            var draft = CharacterDraft(bot: bot)
            draft.avatarData = second
            try draft.save(in: context, editing: bot)
        }
        try edit { bot, context in
            var gallery = try CharacterAvatars(bot: bot)
            #expect(gallery.photos == [second, first])
            gallery.remove(at: 0)
            try gallery.save(to: bot, in: context)
        }
        try edit { bot, _ in
            #expect(bot.avatarData == first && bot.avatarHistoryData == nil)
        }
    }
}

private enum BeforeAvatars {
    @Model
    final class BotModel {
        var id: UUID
        var name = "Luna"
        var subtitle = "Guide"
        var date = "Today"
        var avatarSystemName = "moon"
        var iconColorName = "purple"
        var isPinned = false
        var pinnedSortIndex = 0
        var isArchived = false
        var avatarData: Data?
        var greeting = ""
        var scenariosData: Data?
        var modelOverride: String?
        var modelOverrideServerID: UUID?
        var thinkingEffortOverrideRawValue: String?

        init(id: UUID, avatarData: Data) {
            self.id = id
            self.avatarData = avatarData
        }
    }
}
