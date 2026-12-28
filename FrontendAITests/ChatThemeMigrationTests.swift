import Foundation
import SwiftData
import Testing
@testable import FrontendAI

@MainActor
struct ChatThemeMigrationTests {
    private func character(_ name: String) -> BotModel {
        BotModel(name: name, subtitle: "", date: "", avatarSystemName: "moon", iconColorName: "blue",
                 isPinned: false, greeting: "")
    }

    private func style(_ radius: Double) -> ChatAppearanceSnapshot {
        var result = ChatAppearanceSnapshot.defaultValue
        result.userMessageBubbleCornerRadius = radius
        result.botBubbleOpacity = 0.63
        result.wallpaperPath = "local://chat_wallpaper/\(UUID()).jpg"
        result.wallpaperBlurEnabled = true
        result.messageTextFadeInEnabled = false
        return result
    }

    @Test func legacyOverridesBecomeIndependentEditableThemesAndKeepHigherPriorityChatStyle() throws {
        let suite = "LegacyThemes.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let mira = character("Mira")
        let sameName = character("Mira")
        let inherited = character("Sky")
        let linked = character("Ali")
        let bots = [mira, sameName, inherited, linked]
        let miraStyle = style(18)
        let otherStyle = style(20)
        let chatStyle = style(22)
        let chat = try #require(ChatAppearanceStore.chatID(botID: mira.id, historyID: UUID(), firstMessageID: nil))
        let starters = ChatAppearancePresetStore.load(defaults: defaults)
        ChatAppearancePresetStore.apply(starters[0], to: .global, botID: nil, chatID: nil, defaults: defaults)
        ChatAppearancePresetStore.apply(starters[1], to: .bot, botID: linked.id, chatID: nil, defaults: defaults)
        ChatAppearanceStore.save(miraStyle, to: .bot, botID: mira.id, chatID: nil, defaults: defaults)
        ChatAppearanceStore.save(otherStyle, to: .bot, botID: sameName.id, chatID: nil, defaults: defaults)
        ChatAppearanceStore.save(chatStyle, to: .chat, botID: mira.id, chatID: chat, defaults: defaults)
        ChatAppearancePresetStore.migrateCharacterThemesIfNeeded(for: bots, defaults: defaults)
        let presets = ChatAppearancePresetStore.load(defaults: defaults)
        #expect(presets.count == starters.count + 2)
        #expect(Set(presets.compactMap { $0.migratedBotID == nil ? nil : $0.name }) == ["Mira's Theme", "Mira's Theme (2)"])
        #expect(ChatAppearanceStore.resolved(botID: inherited.id, chatID: nil, defaults: defaults) == starters[0].appearance)
        #expect(ChatAppearanceStore.resolved(botID: linked.id, chatID: nil, defaults: defaults) == starters[1].appearance)
        #expect(ChatAppearanceStore.resolved(botID: mira.id, chatID: nil, defaults: defaults) == miraStyle)
        #expect(ChatAppearanceStore.resolved(botID: sameName.id, chatID: nil, defaults: defaults) == otherStyle)
        var theme = try #require(presets.first { $0.migratedBotID == mira.id })
        #expect(ChatAppearancePresetStore.selectedPresetID(for: .bot, botID: mira.id, chatID: nil, defaults: defaults) == theme.id)
        theme.appearance.userBubbleOpacity = 0.4
        ChatAppearancePresetStore.update(theme, defaults: defaults)
        #expect(ChatAppearanceStore.resolved(botID: mira.id, chatID: nil, defaults: defaults) == theme.appearance)
        #expect(ChatAppearanceStore.resolved(botID: mira.id, chatID: chat, defaults: defaults) == chatStyle)
        let folder = ChatFolder(name: "Private", botIDStrings: [ChatFolder.storageID(for: mira.id)])
        let hidden = PrivateChatVisibility.visibleThemes(from: presets, folders: [folder], isUnlocked: false)
        #expect(hidden.count == presets.count - 1)
        #expect(!hidden.contains { $0.id == theme.id })
        #expect(PrivateChatVisibility.visibleThemes(from: presets, folders: [folder], isUnlocked: true) == presets)
        let remaining = ChatAppearancePresetStore.delete(theme, defaults: defaults)
        let reopened = try #require(UserDefaults(suiteName: suite))
        ChatAppearancePresetStore.migrateCharacterThemesIfNeeded(for: bots, defaults: reopened)
        #expect(ChatAppearancePresetStore.load(defaults: reopened) == remaining)
        #expect(ChatAppearanceStore.resolved(botID: mira.id, chatID: nil, defaults: reopened) == theme.appearance)
    }

    @Test func oldBackupMigratesOnceAndNewBackupDoesNotRecreateDeletedTheme() throws {
        let suite = "RestoredThemes.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let bot = character("Yuki")
        let saved = style(15)
        ChatAppearanceStore.save(saved, to: .bot, botID: bot.id, chatID: nil, defaults: defaults)
        let legacy = try BackupPreferences.capture(defaults: defaults).encoded()
        defaults.set(true, forKey: ChatAppearanceStorageKeys.migratedCharacterThemes)
        try BackupPreferences(data: legacy).apply(to: defaults)
        ChatAppearancePresetStore.migrateCharacterThemesIfNeeded(for: [bot], defaults: defaults)
        let presets = ChatAppearancePresetStore.load(defaults: defaults)
        let preset = try #require(presets.first { $0.migratedBotID == bot.id })
        #expect(preset.name == "Yuki's Theme")
        #expect(preset.appearance == saved)
        let migrated = try BackupPreferences.capture(defaults: defaults).encoded()
        defaults.removePersistentDomain(forName: suite)
        try BackupPreferences(data: migrated).apply(to: defaults)
        ChatAppearancePresetStore.migrateCharacterThemesIfNeeded(for: [bot], defaults: defaults)
        #expect(ChatAppearancePresetStore.load(defaults: defaults) == presets)
        ChatAppearancePresetStore.delete(preset, defaults: defaults)
        let latest = try BackupPreferences.capture(defaults: defaults).encoded()
        defaults.removePersistentDomain(forName: suite)
        try BackupPreferences(data: latest).apply(to: defaults)
        ChatAppearancePresetStore.migrateCharacterThemesIfNeeded(for: [bot], defaults: defaults)
        #expect(!ChatAppearancePresetStore.load(defaults: defaults).contains { $0.migratedBotID == bot.id })
        #expect(ChatAppearanceStore.resolved(botID: bot.id, chatID: nil, defaults: defaults) == saved)
    }

    @Test func interruptedMigrationCanResumeWithoutDuplicatingOrOverwritingRecords() throws {
        let suite = "IncompleteThemes.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let bot = character("Mira")
        let old = style(14)
        let key = ChatAppearanceStore.botOverrideKey(bot.id)
        let catalog = ChatAppearanceStorageKeys.appearancePresets
        defaults.set(try JSONEncoder().encode(old), forKey: key)
        let invalid = Data("invalid".utf8)
        defaults.set(invalid, forKey: catalog)
        ChatAppearancePresetStore.migrateCharacterThemesIfNeeded(for: [bot], defaults: defaults)
        #expect(defaults.data(forKey: catalog) == invalid)
        #expect(defaults.data(forKey: key) != nil)
        var existing = ChatAppearancePreset(name: "Mira's Theme", appearance: old)
        existing.migratedBotID = bot.id
        defaults.set(try JSONEncoder().encode([existing]), forKey: catalog)
        ChatAppearancePresetStore.migrateCharacterThemesIfNeeded(for: [bot], defaults: defaults)
        #expect(ChatAppearancePresetStore.load(defaults: defaults) == [existing])
        #expect(defaults.string(forKey: key) == existing.id.uuidString)
    }
}
