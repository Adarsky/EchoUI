import Foundation
import SwiftData

struct StoryDestination: Hashable, Sendable {
    let botID: UUID
    let historyID: PersistentIdentifier?
    var messageID: UUID?
    var variant: Int?
}

struct StoryMatch: Identifiable, Sendable {
    let id: StoryDestination
    let character: String
    let title: String
    let cover: Data?
    let excerpt: String
    let date: Date?
    let archived: Bool
}

@ModelActor
actor StorySearch {
    func matches(_ query: String, allowed: Set<UUID>) throws -> [StoryMatch] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !allowed.isEmpty, !term.isEmpty else { return [] }
        let characters = try modelContext.fetch(FetchDescriptor<BotModel>()).filter { allowed.contains($0.id) }
        let byID = Dictionary(characters.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var found: [StoryMatch] = []
        var visited: Set<UUID> = []
        let histories = FetchDescriptor<ChatHistory>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        try modelContext.enumerate(histories, batchSize: 50) { history in
            try Task.checkCancellation()
            guard let bot = byID[history.botID] else { return }
            visited.insert(bot.id)
            let title = history.displayTitle
            let start = found.count
            for message in history.messages.sorted(by: { $0.index > $1.index }) {
                try Task.checkCancellation()
                let variantList = !message.isUser && (message.variants?.count ?? 0) > 1
                    ? message.storedVariants : []
                var seen = Set<String>()
                func match(_ text: String, variant: Int? = nil) -> Bool {
                    guard let range = text.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]),
                          seen.insert(text).inserted else { return false }
                    let lower = text.index(range.lowerBound, offsetBy: -44, limitedBy: text.startIndex) ?? text.startIndex
                    let excerpt = (lower == text.startIndex ? "" : "…") + text[lower...].prefix(220)
                    let destination = StoryDestination(botID: bot.id, historyID: history.persistentModelID,
                                                       messageID: message.id, variant: variant)
                    found.append(StoryMatch(id: destination, character: bot.name, title: title, cover: history.storyCover,
                                            excerpt: String(excerpt), date: message.timestamp ?? history.date,
                                            archived: bot.isArchived))
                    return true
                }
                let selected = match(message.displayText)
                for (index, variant) in variantList.enumerated() {
                    try Task.checkCancellation()
                    _ = match(variant.displayText, variant: index)
                }
                if !selected, !message.attachments.isEmpty {
                    _ = match(message.attachments.map(\.name).joined(separator: " · "))
                }
            }
            if start == found.count, title.localizedStandardContains(term) || bot.name.localizedStandardContains(term) {
                let destination = StoryDestination(botID: bot.id, historyID: history.persistentModelID)
                found.append(StoryMatch(id: destination, character: bot.name, title: title, cover: history.storyCover, excerpt: "",
                                        date: history.date, archived: bot.isArchived))
            }
        }
        for bot in characters where !visited.contains(bot.id) && bot.name.localizedStandardContains(term) {
            found.append(StoryMatch(id: StoryDestination(botID: bot.id, historyID: nil), character: bot.name,
                                    title: bot.greeting, cover: nil, excerpt: "", date: nil, archived: bot.isArchived))
        }
        return found
    }
}
