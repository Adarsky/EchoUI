import Foundation
import SwiftData
import Testing
import UIKit
@testable import FrontendAI

struct ChatAppearanceThemeTests {
    @Test func fallingSnowIsIndependentOfThemesAndAppearanceScopes() throws {
        let suite = "ChatAppearanceThemeTests.snow.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let key = ChatAppearanceStorageKeys.snowEnabled
        #expect(!ChatAppearanceDefaults.snowEnabled)
        defaults.set(true, forKey: key)
        let theme = try #require(ChatAppearancePresetStore.load(defaults: defaults).first)
        let bot = UUID()
        for scope in ChatAppearanceScopeKind.allCases {
            ChatAppearancePresetStore.apply(theme, to: scope, botID: bot, chatID: "one", defaults: defaults)
            #expect(defaults.bool(forKey: key))
            ChatAppearanceStore.save(.defaultValue, to: scope, botID: bot, chatID: "one", defaults: defaults)
            #expect(defaults.bool(forKey: key))
            ChatAppearanceStore.reset(scope: scope, botID: bot, chatID: "one", defaults: defaults)
            #expect(defaults.bool(forKey: key))
        }
    }

    @Test func savedStylesOmitSnowAndIgnoreLegacySnowFlags() throws {
        var original = ChatAppearanceSnapshot.defaultValue
        original.botBubbleOpacity = 0.53
        let data = try JSONEncoder().encode(original)
        var payload = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(!payload.keys.contains("snowEnabled"))
        payload["snowEnabled"] = true
        let legacy = try JSONSerialization.data(withJSONObject: payload)
        #expect(try JSONDecoder().decode(ChatAppearanceSnapshot.self, from: legacy) == original)
    }

    @Test func starterThemesPersistOnceAndRespectAnExistingLibrary() throws {
        let suite = "ChatAppearanceThemeTests.start.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let starters = ChatAppearancePresetStore.load(defaults: defaults)
        #expect(starters.map(\.name) == ["Iris", "Lagoon", "Ember"])
        #expect(ChatAppearancePresetStore.load(defaults: defaults) == starters)
        #expect(ChatAppearanceSnapshot.global(defaults: defaults) == .defaultValue)
        #expect(ChatAppearancePresetStore.selectedPresetID(for: .global, botID: nil, chatID: nil, defaults: defaults) == nil)
        for theme in starters {
            ChatAppearancePresetStore.delete(theme, defaults: defaults)
        }
        #expect(ChatAppearancePresetStore.load(defaults: defaults).isEmpty)

        let legacy = ChatAppearancePreset(name: "Saved before update", appearance: .defaultValue)
        defaults.set(try JSONEncoder().encode([legacy]), forKey: ChatAppearanceStorageKeys.appearancePresets)
        ChatAppearancePresetStore.savePreset(named: "Second", appearance: .defaultValue, defaults: defaults)
        let reopened = try #require(UserDefaults(suiteName: suite))
        let themes = ChatAppearancePresetStore.load(defaults: reopened)
        #expect(themes.map(\.name) == ["Second", legacy.name])
        #expect(themes.last == legacy)
    }

    @MainActor
    @Test func assignmentsInheritAndFollowEditsUntilCustomized() throws {
        let suite = "ChatAppearanceThemeTests.links.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let bot = UUID()
        let otherBot = UUID()
        let container = try ModelContainer(for: ChatMessageEntity.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let first = ChatMessageEntity(text: "", isUser: true, index: 0)
        context.insert(first)
        try context.save()
        let chat = try #require(ChatAppearanceStore.chatID(botID: bot, firstMessageID: first.id))
        let themes = ChatAppearancePresetStore.load(defaults: defaults)
        let global = themes[0]
        var character = themes[1]
        let conversation = themes[2]
        ChatAppearancePresetStore.apply(global, to: .global, botID: nil, chatID: nil, defaults: defaults)
        ChatAppearancePresetStore.apply(character, to: .bot, botID: bot, chatID: nil, defaults: defaults)
        #expect(ChatAppearancePresetStore.selectedPresetID(for: .chat, botID: bot, chatID: chat, defaults: defaults) == character.id)
        #expect(ChatAppearanceStore.resolved(botID: otherBot, chatID: nil, defaults: defaults) == global.appearance)

        character.name = "Renamed"
        character.appearance.botBubbleOpacity = 0.63
        ChatAppearancePresetStore.update(character, defaults: defaults)
        #expect(ChatAppearanceStore.resolved(botID: bot, chatID: chat, defaults: defaults) == character.appearance)
        ChatAppearancePresetStore.apply(conversation, to: .chat, botID: bot, chatID: chat, defaults: defaults)
        #expect(ChatAppearanceStore.resolved(botID: bot, chatID: chat, defaults: defaults) == conversation.appearance)
        #expect(ChatAppearancePresetStore.characterIDsByPreset(for: [bot, otherBot], context: context, defaults: defaults)
            == [global.id: Set([otherBot]), character.id: Set([bot]), conversation.id: Set([bot])])

        context.delete(first)
        try context.save()
        #expect(ChatAppearancePresetStore.characterIDsByPreset(for: [bot], context: context, defaults: defaults)[conversation.id] == nil)
        #expect(ChatAppearancePresetStore.characterIDsByPreset(for: [bot], context: context, currentChatID: chat, defaults: defaults)[conversation.id] == Set([bot]))
        ChatAppearancePresetStore.delete(character, defaults: defaults)
        #expect(ChatAppearanceStore.resolved(botID: bot, chatID: nil, defaults: defaults) == character.appearance)
        #expect(ChatAppearancePresetStore.selectedPresetID(for: .bot, botID: bot, chatID: nil, defaults: defaults) == nil)
        ChatAppearanceStore.save(.defaultValue, to: .chat, botID: bot, chatID: chat, defaults: defaults)
        #expect(ChatAppearancePresetStore.characterIDsByPreset(for: [bot, otherBot], context: context, defaults: defaults)
            == [global.id: Set([otherBot])])
        ChatAppearanceStore.reset(scope: .chat, botID: bot, chatID: chat, defaults: defaults)
        #expect(ChatAppearanceStore.resolved(botID: bot, chatID: chat, defaults: defaults) == character.appearance)
    }

    @MainActor
    @Test func sharedWallpaperSurvivesDeletingOneThemeAndResettingOneScope() throws {
        let suite = "ChatAppearanceThemeTests.wallpaper.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let image = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { _ in
            UIColor.blue.setFill()
            UIBezierPath(rect: CGRect(x: 0, y: 0, width: 4, height: 4)).fill()
        }
        let path = try #require(ChatWallpaperStore.saveImage(image))
        defer { ChatWallpaperStore.removeWallpaper(at: path) }
        var appearance = ChatAppearanceSnapshot.defaultValue
        appearance.wallpaperPath = path
        let theme = try #require(ChatAppearancePresetStore.savePreset(named: "Shared", appearance: appearance, defaults: defaults).first)
        let bot = UUID()
        ChatAppearancePresetStore.apply(theme, to: .global, botID: nil, chatID: nil, defaults: defaults)
        ChatAppearancePresetStore.apply(theme, to: .bot, botID: bot, chatID: nil, defaults: defaults)
        ChatAppearancePresetStore.delete(theme, defaults: defaults)
        ChatAppearanceStore.reset(scope: .global, botID: nil, chatID: nil, defaults: defaults)
        #expect(ChatWallpaperStore.loadImage(from: path) != nil)
        ChatAppearanceStore.reset(scope: .bot, botID: bot, chatID: nil, defaults: defaults)
        #expect(ChatWallpaperStore.loadImage(from: path) == nil)
    }
}
