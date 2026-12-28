import Foundation
import Testing
@testable import FrontendAI

struct BackupPreferencesTests {
    @Test func roundTripReplacesOnlyAppSettingsAndPreservesThemeAssignments() throws {
        let suite = "BackupPreferencesTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let bot = UUID()
        let history = UUID()
        let chat = try #require(ChatAppearanceStore.chatID(botID: bot, historyID: history, firstMessageID: nil))
        let persona = UUID()
        let server = UUID()
        var global = ChatAppearanceSnapshot.defaultValue
        global.botBubbleOpacity = 0.56
        global.wallpaperPath = "/old/container/ChatAppearance/chat_wallpaper.jpg"
        global.writeToGlobal(defaults: defaults)
        var custom = ChatAppearanceSnapshot.defaultValue
        custom.wallpaperPath = "local://chat_wallpaper/\(UUID()).jpg"
        let theme = try #require(ChatAppearancePresetStore.savePreset(named: "Night", appearance: custom, defaults: defaults).first)
        ChatAppearancePresetStore.apply(theme, to: .bot, botID: bot, chatID: nil, defaults: defaults)
        custom.userBubbleOpacity = 0.37
        ChatAppearanceStore.save(custom, to: .chat, botID: bot, chatID: chat, defaults: defaults)
        defaults.set(true, forKey: ChatAppearanceStorageKeys.snowEnabled)
        defaults.set(persona.uuidString, forKey: "activePersonaID")
        defaults.set(server.uuidString, forKey: "selectedServerUUID")
        defaults.set(history.uuidString, forKey: ChatHistoryReader.selectionKey(for: bot))
        defaults.set("secret", forKey: "apiKey")
        defaults.set("secret", forKey: "apiModelCatalog.props.v1.example")
        defaults.set("secret", forKey: ChatAppearanceStorageKeys.botAppearancePrefix + "invalid")
        defaults.set("secret", forKey: "pendingStoreBackupRestoreName")
        defaults.set(false, forKey: "apiKeys.unboundMigrationDisabled")

        let data = try BackupPreferences.capture(defaults: defaults).encoded()
        #expect(data.range(of: Data("secret".utf8)) == nil)
        defaults.removePersistentDomain(forName: suite)
        defaults.set("local", forKey: "pendingStoreBackupRestoreName")
        defaults.set(true, forKey: "apiKeys.unboundMigrationDisabled")
        let staleKey = ChatAppearanceStore.botOverrideKey(UUID())
        defaults.set(UUID().uuidString, forKey: staleKey)
        try BackupPreferences(data: data).apply(to: defaults)

        global.wallpaperPath = "local://chat_wallpaper"
        #expect(ChatAppearanceSnapshot.global(defaults: defaults) == global)
        #expect(ChatAppearancePresetStore.load(defaults: defaults).contains(theme))
        #expect(ChatAppearancePresetStore.selectedPresetID(for: .bot, botID: bot, chatID: nil, defaults: defaults) == theme.id)
        #expect(ChatAppearanceStore.resolved(botID: bot, chatID: chat, defaults: defaults) == custom)
        #expect(defaults.bool(forKey: ChatAppearanceStorageKeys.snowEnabled))
        #expect(defaults.string(forKey: "activePersonaID") == persona.uuidString)
        #expect(defaults.string(forKey: "selectedServerUUID") == server.uuidString)
        #expect(defaults.string(forKey: ChatHistoryReader.selectionKey(for: bot)) == history.uuidString)
        #expect(defaults.object(forKey: staleKey) == nil)
        #expect(defaults.bool(forKey: "apiKeys.unboundMigrationDisabled"))
        #expect(defaults.string(forKey: "pendingStoreBackupRestoreName") == "local")
    }

    @Test func rejectsUnrecognizedKeysInvalidValuesAndFileReferencesAtAnyScope() throws {
        var custom = ChatAppearanceSnapshot.defaultValue
        custom.wallpaperPath = "local://chat_wallpaper/../\(UUID()).jpg"
        let preset = ChatAppearancePreset(name: "Invalid", appearance: custom)
        let invalid: [[String: Any]] = [
            ["apiKeys.unboundMigrationDisabled": false],
            ["pendingStoreBackupRestoreName": "foreign"],
            [ChatAppearanceStorageKeys.chatAppearancePrefix + "invalid": UUID().uuidString],
            [ChatAppearanceStorageKeys.snowEnabled: "yes"],
            [ChatAppearanceStorageKeys.userBubbleRed: Double.infinity],
            [ChatAppearanceStorageKeys.wallpaperPath: "/tmp/image.jpg"],
            [ChatAppearanceStorageKeys.appearancePresets: try JSONEncoder().encode([preset])],
            [ChatAppearanceStore.botOverrideKey(UUID()): try JSONEncoder().encode(custom)]
        ]
        for values in invalid {
            let data = try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
            #expect(throws: (any Error).self) { try BackupPreferences(data: data) }
        }
    }
}
