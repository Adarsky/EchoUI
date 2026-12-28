import Foundation

struct ChatPreviewData {
    let subtitle: String
    let dateText: String
}

struct ChatListOrdering {
    private var latest: [UUID: PreviewMessage] = [:]
    private var started = Set<UUID>()
    private(set) var moments: [ChatMoment] = []

    init(bots: [BotModel], histories: [ChatHistory], collectMomentsFor allowed: Set<UUID> = []) {
        let visible = Set(bots.map(\.id))
        for history in histories where visible.contains(history.botID) {
            started.insert(history.botID)
            guard let candidate = lastVisiblePreview(in: history, includeBookmarks: allowed.contains(history.botID),
                                                     moments: &moments) else { continue }
            if let current = latest[history.botID], candidate.date <= current.date { continue }
            latest[history.botID] = candidate
        }
        moments.sort(by: ChatMoment.newestFirst)
    }

    func preview(for bot: BotModel) -> ChatPreviewData {
        guard let item = latest[bot.id] else {
            let greeting = started.contains(bot.id) ? "" : CharacterTextFormatting.normalized(bot.greeting)
            return ChatPreviewData(subtitle: greeting.isEmpty ? "No messages yet" : String(greeting.prefix(1024)),
                                   dateText: formattedMainPageDate(from: bot.date))
        }
        let author = item.message.isUser ? "You" : bot.name
        let content = item.content.prefix(1024).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return ChatPreviewData(subtitle: "\(author): \(content)", dateText: formattedMainPageDate(item.date))
    }

    func byLastConversation(_ bots: [BotModel]) -> [BotModel] {
        return bots.sorted { lhs, rhs in
            switch (latest[lhs.id]?.date, latest[rhs.id]?.date) {
            case let (left?, right?) where left != right:
                return left > right
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            default:
                let comparison = lhs.name.localizedStandardCompare(rhs.name)
                return comparison == .orderedSame
                    ? lhs.id.uuidString < rhs.id.uuidString
                    : comparison == .orderedAscending
            }
        }
    }
}

private typealias PreviewMessage = (message: ChatMessageEntity, date: Date, content: String)

private func lastVisiblePreview(in history: ChatHistory, includeBookmarks: Bool, moments: inout [ChatMoment]) -> PreviewMessage? {
    let messages = history.messages
    // Read each SwiftData relationship once for the list preview and the carousel.
    var last: ChatMessageEntity?
    for message in messages {
        if includeBookmarks, message.bookmarkedAt != nil {
            moments.append(ChatMoment(history: history, message: message))
        }
        if let last, message.index <= last.index { continue }
        last = message
    }
    guard let latest = last else { return nil }

    func preview(_ message: ChatMessageEntity) -> PreviewMessage? {
        let content = message.displayText
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return (message, message.timestamp ?? history.date, content)
    }

    if let candidate = preview(latest) { return candidate }
    // Older stores can have blank trailing messages. A stable sort preserves ties by index.
    for message in messages.sorted(by: { $0.index > $1.index }).dropFirst() {
        if let candidate = preview(message) { return candidate }
    }
    return nil
}

private func formattedMainPageDate(from storedDate: String) -> String {
    guard let date = parsedStoredBotDate(storedDate) else {
        return storedDate
    }

    return formattedMainPageDate(date)
}

private func parsedStoredBotDate(_ storedDate: String) -> Date? {
    let formats = [
        DateFormatter.Style.medium,
        DateFormatter.Style.short
    ]

    for dateStyle in formats {
        let formatter = DateFormatter()
        formatter.dateStyle = dateStyle
        formatter.timeStyle = .none

        if let date = formatter.date(from: storedDate) {
            return date
        }
    }

    return nil
}

private func formattedMainPageDate(_ date: Date, relativeTo now: Date = Date()) -> String {
    let calendar = Calendar.current

    if date >= now.addingTimeInterval(-24 * 60 * 60) {
        return mainPageDateFormatter("HH:mm").string(from: date)
    }

    if let weekAgo = calendar.date(byAdding: .day, value: -7, to: now), date >= weekAgo {
        return mainPageDateFormatter("EEE").string(from: date)
    }

    if calendar.component(.year, from: date) == calendar.component(.year, from: now) {
        return mainPageDateFormatter("d/M").string(from: date)
    }

    return mainPageDateFormatter("d/M/yy").string(from: date)
}

private func mainPageDateFormatter(_ dateFormat: String) -> DateFormatter {
    let formatter = DateFormatter()
    formatter.dateFormat = dateFormat
    return formatter
}
