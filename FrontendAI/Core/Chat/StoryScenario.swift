import Foundation
import SwiftData

struct StoryScenario: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var title = ""
    var greeting = ""
    var prompt = ""
    var cover: Data?

    var normalized: Self {
        var result = self
        result.title = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
        result.greeting = greeting.trimmingCharacters(in: .whitespacesAndNewlines)
        result.prompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        return result
    }

    static func encode(_ scenarios: [Self]) throws -> Data? {
        guard !scenarios.isEmpty else { return nil }
        return try PropertyListEncoder().encode(scenarios.map(\.normalized))
    }

    /// Keep a snapshot. Later changes to the character must not rewrite this story.
    func start(for bot: BotModel, personaID: UUID?, hasPersonaOverride: Bool) -> ChatHistory {
        let messages = ChatMessageModel.initialMessages(greeting: greeting).map {
            ChatMessageEntity(id: $0.id, text: $0.content, isUser: false, index: 0,
                              timestamp: $0.timestamp, isGreeting: true,
                              messageFormatVersion: ChatMessagePersistenceValues.currentFormatVersion)
        }
        let history = ChatHistory(messages: messages, bot: bot, personaID: personaID,
                                  hasPersonaOverride: hasPersonaOverride)
        history.storyTitle = title
        history.storyCover = cover
        history.scenarioPrompt = prompt
        return history
    }
}

extension BotModel {
    var scenarios: [StoryScenario] {
        guard let scenariosData else { return [] }
        return (try? PropertyListDecoder().decode([StoryScenario].self, from: scenariosData)) ?? []
    }
}

extension ChatHistory {
    var displayTitle: String {
        if let storyTitle, !storyTitle.isEmpty { return storyTitle }
        let first = messages.lazy.filter(\.isUser).min { $0.index < $1.index }
            ?? messages.min { $0.index < $1.index }
        let text = first?.displayText.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? "Empty conversation" : String(text.prefix(256))
    }
}
