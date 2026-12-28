import Foundation
import SwiftData

struct MomentDesign: Equatable, Codable, Sendable {
    enum Palette: String, Codable, CaseIterable {
        case harbor = "Harbor"
        case sunset = "Sunset"
        case lagoon = "Lagoon"
        case aurora = "Aurora"
        case custom = "Custom"
    }
    enum Typeface: String, Codable, CaseIterable {
        case serif = "Serif"
        case rounded = "Rounded"
        case standard = "System"
        case mono = "Mono"
    }

    var palette = Palette.harbor
    var typeface = Typeface.serif
    var customFontName: String?
    var top: UInt32 = 0x41357D
    var bottom: UInt32 = 0xC0476F
    var highlight: UInt32 = 0xFFC789
    var photo: Data?
    var useStoryCover = true
    var motion = true
    var strength = 0.72
    var duration = 9.0

    static func decode(_ data: Data?) -> Self {
        guard let data, let value = try? PropertyListDecoder().decode(Self.self, from: data) else { return Self() }
        return value
    }
}

struct ChatMoment: Identifiable {
    let history: ChatHistory
    let message: ChatMessageEntity
    var id: UUID { message.id }
    var design: MomentDesign { MomentDesign.decode(message.momentDesignData) }
    var destination: StoryDestination {
        StoryDestination(botID: history.botID, historyID: history.persistentModelID,
                         messageID: id, variant: message.bookmarkVariant)
    }

    var quote: String {
        if let index = message.bookmarkVariant {
            let variants = message.storedVariants
            if variants.indices.contains(index), !variants[index].content.isEmpty { return variants[index].content }
        }
        return message.displayText
    }

    /// The caller supplies exactly the characters visible in this folder.
    static func collect(histories: [ChatHistory], allowed: Set<UUID>) -> [Self] {
        histories.filter { allowed.contains($0.botID) }.flatMap { history in
            history.messages.compactMap { message in
                message.bookmarkedAt == nil ? nil : Self(history: history, message: message)
            }
        }.sorted(by: newestFirst)
    }

    static func newestFirst(_ left: Self, _ right: Self) -> Bool {
        let a = left.message.bookmarkedAt ?? .distantPast
        let b = right.message.bookmarkedAt ?? .distantPast
        return a == b ? left.id.uuidString < right.id.uuidString : a > b
    }

    @MainActor
    func setBookmark(_ value: Bool, variant: Int = 0, context: ModelContext) throws {
        guard message.modelContext === context, history.modelContext === context else {
            throw CocoaError(.validationMissingMandatoryProperty)
        }
        message.bookmarkedAt = value ? .now : nil
        message.bookmarkVariant = value ? variant : nil
        if !value { message.momentDesignData = nil }
        do { try context.save() }
        catch { context.rollback(); throw error }
    }
}
