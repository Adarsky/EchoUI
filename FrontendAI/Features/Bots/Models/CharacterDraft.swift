import Foundation
import SwiftData

struct CharacterDraft: Equatable {
    var name = ""
    var description = ""
    var greeting = ""
    var scenarios: [StoryScenario] = []
    var avatarData: Data?

    init(bot: BotModel? = nil) {
        if let bot {
            name = bot.name
            description = bot.subtitle
            greeting = bot.greeting
            scenarios = bot.scenarios
            avatarData = bot.avatarData
        }
    }

    var normalized: Self {
        var result = self
        result.name = BotModel.clampedName(name.trimmingCharacters(in: .whitespacesAndNewlines))
        result.description = description.trimmingCharacters(in: .whitespacesAndNewlines)
        result.greeting = greeting.trimmingCharacters(in: .whitespacesAndNewlines)
        return result
    }

    func validationMessage(requiresPhoto: Bool) -> String? {
        let value = normalized
        if value.name.isEmpty {
            return "Add a name to save this character."
        }
        if value.description.isEmpty {
            return "Add a description to save this character."
        }
        if requiresPhoto && avatarData == nil {
            return "Add a photo to create this character."
        }
        return nil
    }

    func hasChanges(from bot: BotModel) -> Bool {
        normalized != Self(bot: bot).normalized
    }

    @MainActor
    func save(in context: ModelContext, editing bot: BotModel?) throws {
        if let bot {
            let previous = Self(bot: bot)
            let previousHistory = bot.avatarHistoryData
            do {
                if avatarData != bot.avatarData {
                    var avatars = try CharacterAvatars(bot: bot)
                    if let avatarData { avatars.select(avatarData) }
                    else { avatars.remove(at: 0) }
                    try avatars.apply(to: bot)
                }
                try normalized.apply(to: bot)
                try context.save()
            } catch {
                // Restore only this editor's fields, preserving other pending work.
                bot.avatarData = previous.avatarData
                bot.avatarHistoryData = previousHistory
                try previous.apply(to: bot)
                throw error
            }
        } else {
            let value = normalized
            let newBot = BotModel(
                name: value.name,
                subtitle: value.description,
                date: Date.now.formatted(date: .abbreviated, time: .omitted),
                avatarSystemName: "person.crop.circle.fill",
                iconColorName: "blue",
                isPinned: false,
                avatarData: value.avatarData,
                greeting: value.greeting
            )
            newBot.scenariosData = try StoryScenario.encode(value.scenarios)
            context.insert(newBot)
            do {
                try context.save()
            } catch {
                context.delete(newBot)
                throw error
            }
        }
    }

    private func apply(to bot: BotModel) throws {
        if scenarios != bot.scenarios { bot.scenariosData = try StoryScenario.encode(scenarios) }
        bot.name = name
        bot.subtitle = description
        bot.greeting = greeting
    }
}
