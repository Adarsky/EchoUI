import Foundation
import SwiftData
import SwiftUI

@Model
class BotModel {
    static let maxNameLength = 24

    var id: UUID
    var name: String
    var subtitle: String
    var date: String
    var avatarSystemName: String
    var iconColorName: String
    var isPinned: Bool
    var pinnedSortIndex: Int = 0
    var isArchived: Bool = false
    var avatarData: Data?
    // Older stores have only avatarData. Keep the saved portraits inside the same backup.
    var avatarHistoryData: Data?
    var greeting: String
    // Optional for lightweight migration. Covers travel with the SQLite backup.
    var scenariosData: Data?
    var modelOverride: String? = nil
    var modelOverrideServerID: UUID? = nil
    var thinkingEffortOverrideRawValue: String? = nil
    
    @Transient
    var avatarImage: Image {
        if let data = avatarData, let uiImage = UIImage(data: data) {
            return Image(uiImage: uiImage)
        } else {
            return Image(systemName: avatarSystemName)
        }
    }


    init(
        id: UUID = UUID(),
        name: String,
        subtitle: String,
        date: String,
        avatarSystemName: String,
        iconColorName: String,
        isPinned: Bool,
        pinnedSortIndex: Int = 0,
        avatarData: Data? = nil,
        greeting: String,
        modelOverride: String? = nil,
        modelOverrideServerID: UUID? = nil,
        thinkingEffortOverrideRawValue: String? = nil
    ) {
        self.id = id
        self.name = Self.clampedName(name)
        self.subtitle = subtitle
        self.date = date
        self.avatarSystemName = avatarSystemName
        self.iconColorName = iconColorName
        self.isPinned = isPinned
        self.pinnedSortIndex = pinnedSortIndex
        self.avatarData = avatarData
        self.greeting = greeting
        self.modelOverride = modelOverride
        self.modelOverrideServerID = modelOverrideServerID
        self.thinkingEffortOverrideRawValue = thinkingEffortOverrideRawValue
    }

    convenience init(from bot: Bot) {
        self.init(
            id: bot.id,
            name: bot.name,
            subtitle: bot.subtitle,
            date: bot.date,
            avatarSystemName: bot.avatarSystemName,
            iconColorName: bot.iconColor.description,
            isPinned: bot.isPinned,
            avatarData: bot.avatarData,
            greeting: bot.greeting
        )
    }
    
    func asBot() -> Bot {
        Bot(
            id: self.id,
            name: self.name,
            avatarSystemName: self.avatarSystemName,
            iconColor: Color(self.iconColorName),
            subtitle: self.subtitle,
            date: self.date,
            isPinned: self.isPinned,
            greeting: self.greeting,
            avatarData: self.avatarData
        )
    }

    static func clampedName(_ value: String) -> String {
        String(value.prefix(maxNameLength))
    }
}
