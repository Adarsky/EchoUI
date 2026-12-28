import Foundation

/// Only user settings travel with the store. Keychain migration flags, pending
/// restores, model caches and system defaults must stay on the current device.
struct BackupPreferences: Sendable {
    static let maximumByteCount = 32 * 1_024 * 1_024
    private typealias Keys = ChatAppearanceStorageKeys
    private let values: [String: any Sendable]

    static func capture(defaults: UserDefaults) throws -> BackupPreferences {
        let snapshot = ChatAppearancePresetStore.mutationLock.withLock {
            defaults.dictionaryRepresentation()
        }
        return try BackupPreferences(snapshot, exporting: true)
    }

    init(data: Data) throws {
        guard data.count <= Self.maximumByteCount,
              let dictionary = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { throw CocoaError(.fileReadCorruptFile) }
        try self.init(dictionary, exporting: false)
    }

    func encoded() throws -> Data {
        let data = try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
        guard data.count <= Self.maximumByteCount else { throw CocoaError(.fileReadTooLarge) }
        return data
    }

    func apply(to defaults: UserDefaults) {
        ChatAppearancePresetStore.mutationLock.withLock {
            // Replace the same set we capture, including overrides absent on the source device.
            for key in defaults.dictionaryRepresentation().keys where values[key] == nil && Self.kind(for: key) != nil {
                defaults.removeObject(forKey: key)
            }
            for (key, value) in values { defaults.set(value, forKey: key) }
            ChatAppearanceStore.bumpRevision(defaults: defaults)
        }
    }

    private enum Kind {
        case flag, number, string, identifier, wallpaper, presets, assignment
    }

    private static func kind(for key: String) -> Kind? {
        switch key {
        case Keys.userBubbleTransparent, Keys.botBubbleTransparent, Keys.userMessageFullWidth,
             Keys.botMessageFullWidth, Keys.wallpaperBlurEnabled, Keys.snowEnabled, Keys.messageTextFadeInEnabled,
             Keys.migratedCharacterThemes,
             ChatSystemPrompt.markdownInstructionsKey, "chatFoldersEnabled", "openRouterBalancePingEnabled",
             "showMainHubAPIStatus", "mainPageAPIStatusDisplayStyleDidMigrate", "showSavedMoments":
            return .flag
        case Keys.userBubbleRed, Keys.userBubbleGreen, Keys.userBubbleBlue, Keys.userBubbleOpacity,
             Keys.botBubbleRed, Keys.botBubbleGreen, Keys.botBubbleBlue, Keys.botBubbleOpacity,
             Keys.userMessageBubbleWidthRatio, Keys.botMessageBubbleWidthRatio, Keys.messageBubbleWidthRatio,
             Keys.userMessageBubbleCornerRadius, Keys.botMessageBubbleCornerRadius,
             Keys.wallpaperBlurRadius, Keys.wallpaperTintOpacity, ChatStreamingStorageKeys.chunkFlushIntervalMs:
            return .number
        case Keys.messageMaterial, Keys.notificationMaterial, Keys.wallpaperBase64, "mainPageAPIStatusDisplayStyle",
             OpenRouterAttributionStorageKeys.httpReferer, OpenRouterAttributionStorageKeys.xTitle,
             OpenRouterAttributionStorageKeys.userAgent:
            return .string
        case "activePersonaID", "selectedServerUUID", "selectedChatFolderID", Keys.globalPresetID:
            return .identifier
        case Keys.wallpaperPath: return .wallpaper
        case Keys.appearancePresets: return .presets
        default: break
        }

        guard key.utf8.count <= 128 else { return nil }
        let parts = key.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2, isUUID(parts[1]) else { return nil }
        switch String(parts[0]) + "." {
        case "lastOpenedChatHistory." where parts.count == 2: return .identifier
        case "chatThinkingEffort." where parts.count == 3 && isUUID(parts[2]): return .string
        case Keys.botAppearancePrefix where parts.count == 2: return .assignment
        case Keys.chatAppearancePrefix where (parts.count == 3 && isUUID(parts[2]))
            || (parts.count == 4 && parts[2] == "history" && isUUID(parts[3])):
            return .assignment
        default: return nil
        }
    }

    private init(_ dictionary: [String: Any], exporting: Bool) throws {
        var result: [String: any Sendable] = [:]
        let invalid = CocoaError(.fileReadCorruptFile)
        for (key, value) in dictionary {
            guard let kind = Self.kind(for: key) else {
                if exporting { continue }
                throw invalid
            }
            switch kind {
            case .flag:
                guard let flag = value as? Bool else { throw invalid }
                result[key] = flag
            case .number:
                guard let number = value as? Double, number.isFinite else { throw invalid }
                switch key {
                case ChatStreamingStorageKeys.chunkFlushIntervalMs:
                    result[key] = ChatStreamingDefaults.clampedChunkFlushIntervalMs(number)
                case Keys.userMessageBubbleCornerRadius, Keys.botMessageBubbleCornerRadius:
                    result[key] = ChatAppearanceDefaults.clampedMessageBubbleCornerRadius(number)
                case Keys.wallpaperBlurRadius: result[key] = ChatAppearanceDefaults.clampedWallpaperBlurRadius(number)
                case Keys.wallpaperTintOpacity: result[key] = ChatAppearanceDefaults.clampedWallpaperTintOpacity(number)
                default: result[key] = min(1, max(0, number))
                }
            case .string:
                guard let text = value as? String else { throw invalid }
                result[key] = text
            case .identifier:
                guard let id = value as? String, Self.isUUID(id)
                    || (key == "selectedServerUUID" && id.isEmpty)
                    || (key == "selectedChatFolderID" && id == ChatFolder.allFolderID) else { throw invalid }
                result[key] = id
            case .wallpaper:
                guard let path = value as? String else { throw invalid }
                result[key] = try Self.wallpaperToken(path, exporting: exporting)
            case .presets:
                guard let data = value as? Data else { throw invalid }
                var presets = try JSONDecoder().decode([ChatAppearancePreset].self, from: data)
                guard Set(presets.map(\.id)).count == presets.count else { throw invalid }
                for index in presets.indices {
                    try Self.normalize(&presets[index].appearance, exporting: exporting)
                }
                result[key] = try JSONEncoder().encode(presets)
            case .assignment:
                if let id = value as? String, Self.isUUID(id) {
                    result[key] = id
                } else {
                    guard let data = value as? Data else { throw invalid }
                    var snapshot = try JSONDecoder().decode(ChatAppearanceSnapshot.self, from: data)
                    try Self.normalize(&snapshot, exporting: exporting)
                    result[key] = try JSONEncoder().encode(snapshot)
                }
            }
        }
        values = result
    }

    private static func normalize(_ snapshot: inout ChatAppearanceSnapshot, exporting: Bool) throws {
        snapshot.wallpaperPath = try wallpaperToken(snapshot.wallpaperPath, exporting: exporting)
        snapshot.userMessageBubbleCornerRadius = snapshot.clampedUserMessageBubbleCornerRadius
        snapshot.botMessageBubbleCornerRadius = snapshot.clampedBotMessageBubbleCornerRadius
        snapshot.userMessageBubbleWidthRatio = snapshot.clampedUserMessageBubbleWidthRatio
        snapshot.botMessageBubbleWidthRatio = snapshot.clampedBotMessageBubbleWidthRatio
        snapshot.wallpaperBlurRadius = snapshot.clampedWallpaperBlurRadius
        snapshot.wallpaperTintOpacity = snapshot.clampedWallpaperTintOpacity
    }

    private static func isUUID(_ text: some StringProtocol) -> Bool {
        text.utf8.count == 36 && UUID(uuidString: String(text)) != nil
    }

    static func isWallpaperFileName(_ name: String) -> Bool {
        name.hasSuffix(".jpg") && isUUID(name.dropLast(4))
    }

    private static func wallpaperToken(_ path: String, exporting: Bool) throws -> String {
        let legacy = "local://chat_wallpaper"
        if path.isEmpty || path == legacy { return path }
        if exporting && path.hasPrefix("/") && path.hasSuffix("/ChatAppearance/chat_wallpaper.jpg") {
            return legacy
        }
        let prefix = legacy + "/"
        guard path.hasPrefix(prefix), isWallpaperFileName(String(path.dropFirst(prefix.count)))
        else { throw CocoaError(.fileReadCorruptFile) }
        return path
    }
}
