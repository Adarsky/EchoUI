import Foundation
import SwiftData

enum ChatAppearancePresetStore {
    // Creating, assigning and deleting a theme can touch both the collection and a scope.
    static let mutationLock = NSRecursiveLock()

    /// Old character overrides stored the style directly instead of a theme ID.
    /// Run once per restored settings set. Later edits and theme deletion can
    /// deliberately create unlinked snapshots and must not recreate a theme.
    @MainActor
    static func migrateCharacterThemesIfNeeded(for bots: [BotModel], defaults: UserDefaults = .standard) {
        guard !bots.isEmpty else { return }
        mutationLock.lock()
        defer { mutationLock.unlock() }
        let marker = ChatAppearanceStorageKeys.migratedCharacterThemes
        guard !defaults.bool(forKey: marker) else { return }
        let decoder = JSONDecoder()
        var candidates: [(id: UUID, name: String, key: String, style: ChatAppearanceSnapshot)] = []
        for bot in bots {
            let key = ChatAppearanceStore.botOverrideKey(bot.id)
            guard let data = defaults.data(forKey: key),
                  let style = try? decoder.decode(ChatAppearanceSnapshot.self, from: data) else { continue }
            let name = bot.name.trimmingCharacters(in: .whitespacesAndNewlines)
            candidates.append((bot.id, name.isEmpty ? "Character" : name, key, style))
        }
        guard !candidates.isEmpty else {
            defaults.set(true, forKey: marker)
            return
        }
        let libraryKey = ChatAppearanceStorageKeys.appearancePresets
        var presets: [ChatAppearancePreset]
        if defaults.object(forKey: libraryKey) != nil {
            // Never replace an unreadable library with starter themes.
            guard let data = defaults.data(forKey: libraryKey),
                  let saved = try? decoder.decode([ChatAppearancePreset].self, from: data) else { return }
            presets = saved
        } else {
            presets = starterThemes()
        }
        var names = Set(presets.map { $0.name.lowercased() })
        var assignments: [String: UUID] = [:]
        for candidate in candidates.sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            // Resume safely if a previous run saved the library before all links.
            if let existing = presets.first(where: { $0.migratedBotID == candidate.id && $0.appearance == candidate.style }) {
                assignments[candidate.key] = existing.id
                continue
            }
            let base = "\(candidate.name)'s Theme"
            var name = base
            var suffix = 2
            while !names.insert(name.lowercased()).inserted {
                name = "\(base) (\(suffix))"
                suffix += 1
            }
            var theme = ChatAppearancePreset(name: name, appearance: candidate.style)
            theme.migratedBotID = candidate.id
            presets.append(theme)
            assignments[candidate.key] = theme.id
        }
        guard let encoded = try? JSONEncoder().encode(presets) else { return }
        defaults.set(encoded, forKey: libraryKey)
        guard defaults.data(forKey: libraryKey) == encoded else { return }
        for (key, id) in assignments { defaults.set(id.uuidString, forKey: key) }
        defaults.set(true, forKey: marker)
        ChatAppearanceStore.bumpRevision(defaults: defaults)
    }

    static func load(defaults: UserDefaults = .standard) -> [ChatAppearancePreset] {
        mutationLock.lock()
        defer { mutationLock.unlock() }

        let key = ChatAppearanceStorageKeys.appearancePresets
        if let data = defaults.data(forKey: key) {
            let presets = try? JSONDecoder().decode([ChatAppearancePreset].self, from: data)
            return (presets ?? []).sorted { $0.createdAt > $1.createdAt }
        }
        let presets = starterThemes()
        persist(presets, defaults: defaults)
        return presets
    }

    @discardableResult
    static func savePreset(
        named name: String,
        appearance: ChatAppearanceSnapshot,
        defaults: UserDefaults = .standard
    ) -> [ChatAppearancePreset] {
        mutationLock.lock()
        defer { mutationLock.unlock() }
        var presets = load(defaults: defaults)
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let preset = ChatAppearancePreset(name: trimmedName.isEmpty ? "Chat Style" : trimmedName, appearance: appearance)
        presets.insert(preset, at: 0)
        persist(presets, defaults: defaults)
        ChatAppearanceStore.bumpRevision(defaults: defaults)
        return presets
    }

    @discardableResult
    static func update(_ preset: ChatAppearancePreset, defaults: UserDefaults = .standard) -> [ChatAppearancePreset] {
        mutationLock.lock()
        defer { mutationLock.unlock() }
        var presets = load(defaults: defaults)
        let name = preset.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = presets.firstIndex(where: { $0.id == preset.id }) else { return presets }
        let oldPath = presets[index].appearance.wallpaperPath
        presets[index].name = name
        presets[index].appearance = preset.appearance
        persist(presets, defaults: defaults)
        if oldPath != preset.appearance.wallpaperPath {
            removeWallpaperIfUnused(oldPath, defaults: defaults)
        }
        ChatAppearanceStore.bumpRevision(defaults: defaults)
        return presets
    }

    @discardableResult
    static func delete(_ preset: ChatAppearancePreset, defaults: UserDefaults = .standard) -> [ChatAppearancePreset] {
        mutationLock.lock()
        defer { mutationLock.unlock() }
        var presets = load(defaults: defaults)
        guard let index = presets.firstIndex(where: { $0.id == preset.id }) else { return presets }
        let deleted = presets.remove(at: index)

        // Keep the last appearance in places that used this theme, including its wallpaper.
        for (key, value) in defaults.dictionaryRepresentation() where value as? String == deleted.id.uuidString {
            if key == ChatAppearanceStorageKeys.globalPresetID {
                deleted.appearance.writeToGlobal(defaults: defaults)
                defaults.removeObject(forKey: key)
            } else if isOverrideKey(key) {
                ChatAppearanceStore.saveOverride(deleted.appearance, forKey: key, defaults: defaults)
            }
        }
        persist(presets, defaults: defaults)
        removeWallpaperIfUnused(deleted.appearance.wallpaperPath, defaults: defaults)
        ChatAppearanceStore.bumpRevision(defaults: defaults)
        return presets
    }

    static func apply(
        _ preset: ChatAppearancePreset,
        to scope: ChatAppearanceScopeKind,
        botID: UUID?,
        chatID: String?,
        defaults: UserDefaults = .standard
    ) {
        mutationLock.lock()
        defer { mutationLock.unlock() }
        guard load(defaults: defaults).contains(where: { $0.id == preset.id }),
              let key = scopeKey(scope, botID: botID, chatID: chatID) else { return }

        let previousWallpaper = ChatAppearanceStore.snapshot(for: scope, botID: botID, chatID: chatID, defaults: defaults).wallpaperPath
        if scope == .global {
            defaults.removeObject(forKey: ChatAppearanceStorageKeys.wallpaperPath)
        }
        defaults.set(preset.id.uuidString, forKey: key)
        removeWallpaperIfUnused(previousWallpaper, defaults: defaults)
        ChatAppearanceStore.bumpRevision(defaults: defaults)
    }

    static func selectedPresetID(
        for scope: ChatAppearanceScopeKind,
        botID: UUID?,
        chatID: String?,
        defaults: UserDefaults = .standard
    ) -> UUID? {
        // A custom snapshot at a more specific scope stops inheritance, even if it looks identical.
        if scope == .chat, let chatID, let assignment = defaults.object(forKey: ChatAppearanceStore.chatOverrideKey(chatID)) {
            return (assignment as? String).flatMap(UUID.init(uuidString:))
        }
        if scope != .global, let botID, let assignment = defaults.object(forKey: ChatAppearanceStore.botOverrideKey(botID)) {
            return (assignment as? String).flatMap(UUID.init(uuidString:))
        }
        return defaults.string(forKey: ChatAppearanceStorageKeys.globalPresetID).flatMap(UUID.init(uuidString:))
    }

    @MainActor
    static func characterIDsByPreset(
        for botIDs: [UUID],
        context: ModelContext,
        currentChatID: String? = nil,
        defaults: UserDefaults = .standard
    ) -> [UUID: Set<UUID>] {
        let knownBots = Set(botIDs)
        var result: [UUID: Set<UUID>] = [:]
        for botID in knownBots {
            if let presetID = selectedPresetID(for: .bot, botID: botID, chatID: nil, defaults: defaults) {
                result[presetID, default: []].insert(botID)
            }
        }

        let prefix = ChatAppearanceStorageKeys.chatAppearancePrefix
        var assignedChats: [(botID: UUID, firstMessageID: UUID, presetID: UUID)] = []
        var assignedHistories: [UUID: (botID: UUID, presetID: UUID)] = [:]
        for (key, value) in defaults.dictionaryRepresentation() where key.hasPrefix(prefix) {
            let chatID = key.dropFirst(prefix.count)
            let components = chatID.split(separator: ".")
            guard let rawID = value as? String, let presetID = UUID(uuidString: rawID),
                  components.count == 2 || (components.count == 3 && components[1] == "history"),
                  let botID = UUID(uuidString: String(components[0])), knownBots.contains(botID),
                  let scopeID = UUID(uuidString: String(components[components.count - 1])) else { continue }
            if let currentChatID, chatID == currentChatID {
                result[presetID, default: []].insert(botID)
            } else if components.count == 3 {
                assignedHistories[scopeID] = (botID, presetID)
            } else {
                assignedChats.append((botID, scopeID, presetID))
            }
        }

        if !assignedHistories.isEmpty {
            let candidates = Array(assignedHistories.keys)
            var descriptor = FetchDescriptor<ChatHistory>(predicate: #Predicate {
                $0.historyID.flatMap { candidates.contains($0) } ?? false
            })
            descriptor.propertiesToFetch = [\.historyID, \.botID]
            for history in (try? context.fetch(descriptor)) ?? [] {
                guard let id = history.historyID, let assignment = assignedHistories[id],
                      assignment.botID == history.botID else { continue }
                result[assignment.presetID, default: []].insert(assignment.botID)
            }
        }

        // Older scope keys may outlive their conversation. Fetch only the matching first-message IDs.
        guard !assignedChats.isEmpty else { return result }
        let candidates = assignedChats.map(\.firstMessageID)
        var descriptor = FetchDescriptor<ChatMessageEntity>(predicate: #Predicate {
            $0.index == 0 && candidates.contains($0.id)
        })
        descriptor.propertiesToFetch = [\.id]
        let liveMessageIDs = Set((try? context.fetch(descriptor))?.map(\.id) ?? [])
        for assignment in assignedChats where liveMessageIDs.contains(assignment.firstMessageID) {
            result[assignment.presetID, default: []].insert(assignment.botID)
        }
        return result
    }

    static func assignedPreset(forKey key: String, defaults: UserDefaults) -> ChatAppearancePreset? {
        guard let rawID = defaults.string(forKey: key), let id = UUID(uuidString: rawID) else { return nil }
        return load(defaults: defaults).first { $0.id == id }
    }

    static func removeWallpaperIfUnused(_ path: String, defaults: UserDefaults = .standard) {
        guard !path.isEmpty else { return }
        let globalPath = defaults.string(forKey: ChatAppearanceStorageKeys.wallpaperPath) ?? ""
        guard !ChatWallpaperStore.referencesSameWallpaper(path, globalPath),
              !load(defaults: defaults).contains(where: { ChatWallpaperStore.referencesSameWallpaper(path, $0.appearance.wallpaperPath) })
        else { return }

        for (key, value) in defaults.dictionaryRepresentation() where isOverrideKey(key) {
            if let data = value as? Data,
               let snapshot = try? JSONDecoder().decode(ChatAppearanceSnapshot.self, from: data),
               ChatWallpaperStore.referencesSameWallpaper(path, snapshot.wallpaperPath) {
                return
            }
        }
        ChatWallpaperStore.removeWallpaper(at: path)
    }

    private static func scopeKey(_ scope: ChatAppearanceScopeKind, botID: UUID?, chatID: String?) -> String? {
        switch scope {
        case .global: ChatAppearanceStorageKeys.globalPresetID
        case .bot: botID.map(ChatAppearanceStore.botOverrideKey)
        case .chat: chatID.map(ChatAppearanceStore.chatOverrideKey)
        }
    }

    private static func isOverrideKey(_ key: String) -> Bool {
        key.hasPrefix(ChatAppearanceStorageKeys.botAppearancePrefix) || key.hasPrefix(ChatAppearanceStorageKeys.chatAppearancePrefix)
    }

    private static func persist(_ presets: [ChatAppearancePreset], defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(presets) else { return }
        defaults.set(data, forKey: ChatAppearanceStorageKeys.appearancePresets)
    }

    private static func starterThemes() -> [ChatAppearancePreset] {
        let createdAt = Date.now
        func theme(_ name: String, _ index: Int, user: (Double, Double, Double), bot: (Double, Double, Double), radius: Double) -> ChatAppearancePreset {
            var appearance = ChatAppearanceSnapshot.defaultValue
            (appearance.userBubbleRed, appearance.userBubbleGreen, appearance.userBubbleBlue) = user
            (appearance.botBubbleRed, appearance.botBubbleGreen, appearance.botBubbleBlue) = bot
            appearance.userBubbleOpacity = 0.85
            appearance.botBubbleOpacity = 0.25
            appearance.userMessageBubbleCornerRadius = radius
            appearance.botMessageBubbleCornerRadius = radius
            return ChatAppearancePreset(name: name, createdAt: createdAt.addingTimeInterval(-Double(index)), appearance: appearance)
        }

        return [
            theme("Iris", 0, user: (0.37, 0.27, 0.69), bot: (0.64, 0.57, 0.80), radius: 19),
            theme("Lagoon", 1, user: (0.05, 0.43, 0.43), bot: (0.36, 0.66, 0.59), radius: 22),
            theme("Ember", 2, user: (0.64, 0.29, 0.18), bot: (0.77, 0.56, 0.41), radius: 14)
        ]
    }
}
