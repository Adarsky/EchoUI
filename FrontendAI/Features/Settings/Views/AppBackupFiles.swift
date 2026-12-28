import Foundation

/// A full recovery point is identified by its preferences file. Only the
/// app's own wallpaper and draft layouts may accompany a portable database.
enum AppBackupFiles {
    static let preferencesName = "Preferences.plist"
    static let appearanceName = "ChatAppearance"
    private static let wallpaperFolder = "Wallpapers"
    private static let legacyWallpaper = "chat_wallpaper.jpg"

    static func appearance(in root: URL) -> URL {
        root.appendingPathComponent(appearanceName, isDirectory: true)
    }

    static func isAllowed(path: String, size: Int64) -> Bool {
        guard path.utf8.count <= 128 else { return false }
        let parts = path.components(separatedBy: "/")
        switch parts.count {
        case 1:
            return path == "FrontendAI.store"
                || (path == preferencesName && size <= BackupPreferences.maximumByteCount)
        case 2:
            if parts[0] == appearanceName { return parts[1] == legacyWallpaper }
            let name = parts[1]
            return parts[0] == "ChatDrafts" && name.hasSuffix(".draft") && name.utf8.count == 42
                && UUID(uuidString: String(name.dropLast(6))) != nil && size <= ChatDraftStore.maximumDraftByteCount
        case 3:
            return parts[0] == appearanceName && parts[1] == wallpaperFolder
                && BackupPreferences.isWallpaperFileName(parts[2])
        default:
            return false
        }
    }

    static func preferences(in root: URL) throws -> BackupPreferences {
        let file = root.appendingPathComponent(preferencesName)
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              let size = attributes[.size] as? NSNumber, size.int64Value <= BackupPreferences.maximumByteCount else {
            throw BackupArchiveError.corrupt
        }
        return try BackupPreferences(data: Data(contentsOf: file))
    }

    static func write(_ preferences: BackupPreferences, in root: URL) throws {
        try preferences.encoded().write(
            to: root.appendingPathComponent(preferencesName), options: [.atomic, .completeFileProtection]
        )
    }

    static func wallpaperPaths(in root: URL) throws -> [String] {
        let manager = FileManager.default
        let folder = appearance(in: root)
        guard manager.fileExists(atPath: folder.path) else { return [] }
        try checkType(folder, .typeDirectory)
        var paths: [String] = []
        for child in try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            switch child.lastPathComponent {
            case legacyWallpaper:
                try checkType(child, .typeRegular)
                paths.append("\(appearanceName)/\(legacyWallpaper)")
            case wallpaperFolder:
                try checkType(child, .typeDirectory)
                for file in try manager.contentsOfDirectory(at: child, includingPropertiesForKeys: nil) {
                    try checkType(file, .typeRegular)
                    guard BackupPreferences.isWallpaperFileName(file.lastPathComponent) else {
                        throw StoreBackupCleanupError.unsafeDirectory
                    }
                    paths.append("\(appearanceName)/\(wallpaperFolder)/\(file.lastPathComponent)")
                }
            default:
                throw StoreBackupCleanupError.unsafeDirectory
            }
        }
        return paths
    }

    private static func checkType(_ url: URL, _ type: FileAttributeType) throws {
        guard try FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType == type else {
            throw StoreBackupCleanupError.unsafeDirectory
        }
    }

    /// Capture side files before the potentially long SQLite snapshot. A
    /// re-export always uses the settings and files saved with that database.
    static func stage(
        from source: URL, in directory: URL, liveDefaults: UserDefaults?
    ) throws -> [String] {
        let manager = FileManager.default
        let preferences: BackupPreferences
        if let liveDefaults {
            preferences = try .capture(defaults: liveDefaults)
        } else {
            preferences = try self.preferences(in: source)
        }
        try write(preferences, in: directory)
        var paths = try wallpaperPaths(in: source)
        let drafts = ChatDraftStore.directory(in: source)
        if manager.fileExists(atPath: drafts.path) {
            paths += try ChatDraftStore.validatedFiles(in: drafts).map {
                "\(drafts.lastPathComponent)/\($0.lastPathComponent)"
            }
        }
        for path in paths {
            try Task.checkCancellation()
            let destination = directory.appendingPathComponent(path)
            try StoreFileProtectionManager.protectDirectory(destination.deletingLastPathComponent(), excludeFromDeviceBackup: false)
            try manager.copyItem(at: source.appendingPathComponent(path), to: destination)
            try StoreFileProtectionManager.protectItem(destination)
        }
        return [preferencesName] + paths
    }
}
