import Foundation
import SwiftData

/// The first image is the public avatar. The archive stores only prior images,
/// newest first, so all existing readers can continue using BotModel.avatarData.
struct CharacterAvatars: Equatable {
    private(set) var photos: [Data]

    init(current: Data?) {
        photos = current.map { [$0] } ?? []
    }

    init(bot: BotModel) throws {
        self.init(current: bot.avatarData)
        if let archive = bot.avatarHistoryData {
            photos += try PropertyListDecoder().decode([Data].self, from: archive)
        }
    }

    mutating func select(_ data: Data) {
        guard data != photos.first else { return }
        photos.removeAll { $0 == data }
        photos.insert(data, at: 0)
    }

    mutating func remove(at index: Int) {
        guard photos.indices.contains(index) else { return }
        photos.remove(at: index)
    }

    func apply(to bot: BotModel) throws {
        let archive = photos.count > 1 ? try PropertyListEncoder().encode(Array(photos.dropFirst())) : nil
        bot.avatarData = photos.first
        bot.avatarHistoryData = archive
    }

    @MainActor
    func save(to bot: BotModel, in context: ModelContext) throws {
        let avatar = bot.avatarData
        let archive = bot.avatarHistoryData
        try apply(to: bot)
        do {
            try context.save()
        } catch {
            bot.avatarData = avatar
            bot.avatarHistoryData = archive
            throw error
        }
    }
}
