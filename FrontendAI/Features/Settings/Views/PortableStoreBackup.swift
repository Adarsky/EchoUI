import Foundation
import SQLite3

enum PortableStoreBackup {
    static let fileExtension = "frontendai-backup"
    // Disk-backed transfers are limited only by the platform's addressable file
    // size. Only legacy JSON/base64 decoding needs small, in-memory limits.
    static let maximumStoreByteCount = Int.max
    static let maximumArchiveByteCount = 128 * 1_024 * 1_024

    private static let format = "frontendai-store-backup-v1"
    private static let maximumDecodedByteCount = 96 * 1_024 * 1_024
    private static let allowedFileNames = Set([
        "FrontendAI.store",
        "FrontendAI.store-shm",
        "FrontendAI.store-wal"
    ])

    static func makeBackupFile(
        from files: [StoreRecoveryFileSnapshot],
        snapshotLiveStore: Bool = false,
        includeAppData: Bool = false,
        password: String? = nil,
        defaults: UserDefaults = .standard,
        encryptionEvent: (@Sendable (BackupEncryptionEvent) -> Void)? = nil,
        progress: (@Sendable (Double) -> Void)? = nil
    ) throws -> URL {
        try Task.checkCancellation()
        guard let storeFile = files.first(where: { $0.exists && $0.name == "FrontendAI.store" }) else {
            throw PortableStoreBackupError.noStoreFile
        }
        let fileManager = FileManager.default
        let directory = fileManager.temporaryDirectory
            .appendingPathComponent("FrontendAI-Export-\(UUID().uuidString)", isDirectory: true)
        let staging = directory.appendingPathComponent("Contents", isDirectory: true)
        let destination = directory.appendingPathComponent("FrontendAI.\(fileExtension)")
        let report = password == nil ? nil : encryptionEvent
        do {
            report?(.collecting)
            try StoreFileProtectionManager.protectDirectory(directory, excludeFromDeviceBackup: true)
            try StoreFileProtectionManager.protectDirectory(staging, excludeFromDeviceBackup: true)
            var paths = [storeFile.name]
            if includeAppData {
                paths += try AppBackupFiles.stage(
                    from: storeFile.url.deletingLastPathComponent(), in: staging,
                    liveDefaults: snapshotLiveStore ? defaults : nil
                )
            }

            report?(.snapshot)
            let snapshot = staging.appendingPathComponent(storeFile.name)
            if snapshotLiveStore {
                try PortableStoreSnapshot.write(from: storeFile.url, to: snapshot)
            } else {
                // Opening a WAL database can change its sidecars. Work on a copy
                // so exporting never modifies the saved recovery point.
                let source = directory.appendingPathComponent("Source", isDirectory: true)
                try StoreFileProtectionManager.protectDirectory(source, excludeFromDeviceBackup: true)
                for file in files where file.exists && allowedFileNames.contains(file.name) {
                    try copyStoreFile(from: file.url, to: source.appendingPathComponent(file.name))
                }
                try PortableStoreSnapshot.write(from: source.appendingPathComponent(storeFile.name), to: snapshot)
                try fileManager.removeItem(at: source)
            }
            try Task.checkCancellation()
            if includeAppData || password != nil {
                try BackupArchive.write(
                    from: staging, paths: paths, to: destination, password: password,
                    encryptionEvent: report, progress: progress
                )
            } else {
                try fileManager.moveItem(at: snapshot, to: destination)
            }
            try fileManager.removeItem(at: staging)
            try Task.checkCancellation()
            return destination
        } catch {
            try? fileManager.removeItem(at: directory)
            throw error
        }
    }

    static func importBackupFile(
        at url: URL,
        storeURL: URL = StoreRecoveryManager.defaultStoreURL(),
        password: String? = nil,
        progress: (@Sendable (Double) -> Void)? = nil
    ) throws -> StoreBackupSnapshot {
        try Task.checkCancellation()
        let header: Data
        do {
            let input = try FileHandle(forReadingFrom: url)
            defer { try? input.close() }
            header = try input.read(upToCount: BackupArchive.magic.count) ?? Data()
        }
        let isArchive = header == BackupArchive.magic
        guard isArchive || (password == nil && header == Data("SQLite format 3\0".utf8)) else {
            guard password == nil else { throw BackupArchiveError.corrupt }
            return try importBackupData(readImportData(from: url), storeURL: storeURL)
        }

        return try stageImport(storeURL: storeURL) { staging in
            if isArchive {
                try BackupArchive.unpack(at: url, into: staging, password: password, progress: progress)
            } else {
                let store = staging.appendingPathComponent("FrontendAI.store")
                try copyBoundedFile(from: url, to: store, maximumByteCount: maximumStoreByteCount, progress: progress)
            }
        }
    }

    private static func stageImport(
        storeURL: URL, extract: (URL) throws -> Void
    ) throws -> StoreBackupSnapshot {
        let manager = FileManager.default
        let root = StoreBackupManager.backupsRootURL(for: storeURL)
        // Keep interrupted, potentially decrypted imports out of persistent
        // recovery storage. Both locations are on the app container volume.
        let staging = manager.temporaryDirectory.appendingPathComponent("FrontendAI-Import-\(UUID())", isDirectory: true)
        try StoreFileProtectionManager.protectDirectory(root, excludeFromDeviceBackup: true)
        defer { try? manager.removeItem(at: staging) }
        try StoreFileProtectionManager.protectDirectory(staging, excludeFromDeviceBackup: true)
        try extract(staging)
        try StoreBackupCleanup.validateContents(of: staging, storeURL: storeURL)
        try StoreBackupValidation.validate(staging.appendingPathComponent("FrontendAI.store"))
        try Task.checkCancellation()
        let directory = importedBackupURL(for: storeURL)
        try manager.moveItem(at: staging, to: directory)
        return StoreRecoveryManager.backupSnapshot(in: directory, storeURL: storeURL)
    }

    /// The source is already local and closed. Prefer a copy-on-write APFS
    /// clone for validation and saved backups, falling back to streaming.
    static func copyStoreFile(from source: URL, to destination: URL) throws {
        try Task.checkCancellation()
        guard try FileManager.default.attributesOfItem(atPath: source.path)[.type] as? FileAttributeType == .typeRegular else {
            throw PortableStoreBackupError.invalidStoreFile
        }
        if clonefile(source.path, destination.path, 0) == 0 {
            try StoreFileProtectionManager.protectItem(destination)
        } else {
            try copyBoundedFile(from: source, to: destination, maximumByteCount: maximumStoreByteCount)
        }
    }

    /// Bounded, cancellable disk-to-disk transfer; never materializes the store in memory.
    @discardableResult
    static func copyBoundedFile(
        from source: URL, to destination: URL, maximumByteCount: Int,
        progress: (@Sendable (Double) -> Void)? = nil
    ) throws -> Int {
        let values = try source.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true else { throw PortableStoreBackupError.invalidStoreFile }
        guard let fileSize = values.fileSize, fileSize <= maximumByteCount else {
            throw PortableStoreBackupError.storeTooLarge
        }
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        try Data().write(to: destination, options: [.atomic, .completeFileProtection])
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }
        var written = 0
        while true {
            try Task.checkCancellation()
            let count = try autoreleasepool {
                guard let chunk = try input.read(upToCount: 1_024 * 1_024), !chunk.isEmpty else { return 0 }
                guard chunk.count <= fileSize - written else { throw PortableStoreBackupError.invalidStoreFile }
                try output.write(contentsOf: chunk)
                return chunk.count
            }
            if count == 0 { break }
            written += count
            progress?(Double(written) / Double(fileSize))
        }
        guard written == fileSize else { throw PortableStoreBackupError.invalidStoreFile }
        try output.synchronize()
        try StoreFileProtectionManager.protectItem(destination)
        return written
    }

    #if DEBUG
    // Regression fixtures for the old reader use the same sanitized database.
    static func makeBackupData(
        from files: [StoreRecoveryFileSnapshot],
        snapshotLiveStore: Bool = false
    ) throws -> Data {
        let snapshot = try makeBackupFile(from: files, snapshotLiveStore: snapshotLiveStore)
        defer { FrontendAIBackupDocument(url: snapshot).removeTemporaryFile() }
        let file = StoreRecoveryFileSnapshot(url: snapshot)
        guard file.byteCount <= maximumDecodedByteCount else {
            throw PortableStoreBackupError.decodedPayloadTooLarge
        }
        let payload = PortableStoreBackupPayload(
            format: format, createdAt: Date(),
            files: [PortableStoreBackupFile(name: "FrontendAI.store", data: try Data(contentsOf: snapshot), modifiedAt: file.modifiedAt)]
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let encoded = try encoder.encode(payload)
        guard encoded.count <= maximumArchiveByteCount else {
            throw PortableStoreBackupError.archiveTooLarge
        }
        return encoded
    }
    #endif

    static func importBackupData(_ data: Data, storeURL: URL = StoreRecoveryManager.defaultStoreURL()) throws -> StoreBackupSnapshot {
        guard data.count <= maximumArchiveByteCount else {
            throw PortableStoreBackupError.archiveTooLarge
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let payload = try decoder.decode(PortableStoreBackupPayload.self, from: data)

        guard payload.format == format else {
            throw PortableStoreBackupError.unsupportedFormat
        }

        guard payload.files.contains(where: { $0.name == "FrontendAI.store" }) else {
            throw PortableStoreBackupError.noStoreFile
        }

        let fileNames = payload.files.map(\.name)
        guard payload.files.count <= allowedFileNames.count,
              Set(fileNames).count == fileNames.count,
              fileNames.allSatisfy(allowedFileNames.contains) else {
            throw PortableStoreBackupError.invalidFileList
        }

        let totalDecodedBytes = payload.files.reduce(into: 0) { total, file in
            total += file.data.count
        }
        guard totalDecodedBytes <= maximumDecodedByteCount else {
            throw PortableStoreBackupError.decodedPayloadTooLarge
        }

        guard let mainStore = payload.files.first(where: { $0.name == "FrontendAI.store" }),
              mainStore.data.starts(with: Data("SQLite format 3\0".utf8)) else {
            throw PortableStoreBackupError.invalidStoreFile
        }

        return try stageImport(storeURL: storeURL) { staging in
            for file in payload.files {
                try Task.checkCancellation()
                let destination = staging.appendingPathComponent(file.name)
                try file.data.write(to: destination, options: [.atomic, .completeFileProtection])
            }
        }
    }

    static func defaultFileName(prefix: String = "FrontendAI") -> String {
        "\(prefix)-\(backupTimestamp(for: Date())).\(fileExtension)"
    }

    static func readImportData(from url: URL) throws -> Data {
        let fileSize = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
        if let fileSize, fileSize > maximumArchiveByteCount {
            throw PortableStoreBackupError.archiveTooLarge
        }

        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        guard data.count <= maximumArchiveByteCount else {
            throw PortableStoreBackupError.archiveTooLarge
        }
        return data
    }

    private static func backupTimestamp(for date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
            .string(from: date)
            .replacingOccurrences(of: ":", with: "-")
    }

    private static func importedBackupURL(for storeURL: URL) -> URL {
        StoreBackupManager.backupsRootURL(for: storeURL).appendingPathComponent(
            "Imported-\(backupTimestamp(for: Date()))-\(String(UUID().uuidString.prefix(8)))",
            isDirectory: true
        )
    }
}

private struct PortableStoreBackupPayload: Codable {
    let format: String
    let createdAt: Date
    let files: [PortableStoreBackupFile]
}

private struct PortableStoreBackupFile: Codable {
    let name: String
    let data: Data
    let modifiedAt: Date
}

enum PortableStoreBackupError: LocalizedError {
    case noStoreFile
    case unsupportedFormat
    case archiveTooLarge
    case decodedPayloadTooLarge
    case storeTooLarge
    case invalidFileList
    case invalidStoreFile
    case incompatibleStore
    case snapshotFailed(String)

    var errorDescription: String? {
        switch self {
        case .noStoreFile:
            return "No FrontendAI.store file was found in this backup."
        case .unsupportedFormat:
            return "This file is not a supported FrontendAI backup."
        case .archiveTooLarge:
            return "This backup file is too large to import safely."
        case .decodedPayloadTooLarge:
            return "The legacy backup contents exceed the 96 MB limit. Export a new backup with the current app version."
        case .storeTooLarge:
            return "This data store exceeds the supported file size."
        case .invalidFileList:
            return "The backup contains unexpected or duplicate store files."
        case .invalidStoreFile:
            return "The backup does not contain a valid SQLite store file."
        case .incompatibleStore:
            return "The backup is not a compatible FrontendAI data store."
        case let .snapshotFailed(message):
            return "The active store snapshot could not be created: \(message)"
        }
    }
}

enum SQLiteStoreSnapshot {
    static func makeSnapshotData(from sourceURL: URL, maximumByteCount: Int) throws -> Data {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FrontendAI-Snapshot-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try StoreFileProtectionManager.protectDirectory(directory, excludeFromDeviceBackup: true)
        let destination = directory.appendingPathComponent("FrontendAI.store")
        try writeSnapshot(from: sourceURL, to: destination, maximumByteCount: maximumByteCount)
        return try Data(contentsOf: destination)
    }

    /// Progress is delivered synchronously on the caller's executor after each copied chunk.
    static func writeSnapshot(
        from sourceURL: URL,
        to destinationURL: URL,
        maximumByteCount: Int,
        progress: (_ remainingPages: Int, _ totalPages: Int) throws -> Void = { _, _ in }
    ) throws {
        try Task.checkCancellation()
        // Create the destination with protection before SQLite writes any private data.
        try Data().write(to: destinationURL, options: [.atomic, .completeFileProtection])
        var succeeded = false
        defer {
            if !succeeded {
                for url in StoreBackupManager.storeFileURLs(for: destinationURL) + [URL(fileURLWithPath: destinationURL.path + "-journal")] {
                    try? FileManager.default.removeItem(at: url)
                }
            }
        }

        var sourceDatabase: OpaquePointer?
        var destinationDatabase: OpaquePointer?

        guard sqlite3_open_v2(
            sourceURL.path,
            &sourceDatabase,
            SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX,
            nil
        ) == SQLITE_OK else {
            let message = sqliteMessage(from: sourceDatabase)
            if let sourceDatabase { sqlite3_close(sourceDatabase) }
            throw PortableStoreBackupError.snapshotFailed(message)
        }
        defer {
            if let sourceDatabase {
                sqlite3_close(sourceDatabase)
            }
        }

        // Pin one read snapshot for the entire copy. Otherwise, commits from
        // SwiftData's connection can restart every incremental backup step and
        // keep a large export running forever without returning SQLITE_BUSY.
        // WAL writers can continue while this connection holds its read transaction.
        guard sqlite3_exec(sourceDatabase, "BEGIN", nil, nil, nil) == SQLITE_OK else {
            throw PortableStoreBackupError.snapshotFailed(sqliteMessage(from: sourceDatabase))
        }
        defer {
            if let sourceDatabase {
                sqlite3_exec(sourceDatabase, "ROLLBACK", nil, nil, nil)
            }
        }
        let pageSize = try integerPragma("page_size", in: sourceDatabase)
        let pageCount = try integerPragma("page_count", in: sourceDatabase)
        guard pageSize > 0, pageCount <= Int64(maximumByteCount) / pageSize else {
            throw PortableStoreBackupError.storeTooLarge
        }

        guard sqlite3_open_v2(
            destinationURL.path,
            &destinationDatabase,
            SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX,
            nil
        ) == SQLITE_OK else {
            let message = sqliteMessage(from: destinationDatabase)
            if let destinationDatabase { sqlite3_close(destinationDatabase) }
            throw PortableStoreBackupError.snapshotFailed(message)
        }
        defer {
            if let destinationDatabase {
                sqlite3_close(destinationDatabase)
            }
        }

        var backupHandle = sqlite3_backup_init(destinationDatabase, "main", sourceDatabase, "main")
        guard let backup = backupHandle else {
            throw PortableStoreBackupError.snapshotFailed(sqliteMessage(from: destinationDatabase))
        }
        defer {
            if let backupHandle {
                sqlite3_backup_finish(backupHandle)
            }
        }

        var result: Int32 = SQLITE_OK
        var retryCount = 0
        repeat {
            try Task.checkCancellation()
            result = sqlite3_backup_step(backup, 256)
            guard Int64(sqlite3_backup_pagecount(backup)) <= Int64(maximumByteCount) / pageSize else {
                throw PortableStoreBackupError.storeTooLarge
            }
            if result == SQLITE_OK || result == SQLITE_DONE {
                try progress(Int(sqlite3_backup_remaining(backup)), Int(sqlite3_backup_pagecount(backup)))
            }
            if result == SQLITE_BUSY || result == SQLITE_LOCKED {
                retryCount += 1
                guard retryCount <= 200 else {
                    throw PortableStoreBackupError.snapshotFailed("The database remained busy.")
                }
                sqlite3_sleep(25)
            }
        } while result == SQLITE_OK || result == SQLITE_BUSY || result == SQLITE_LOCKED

        guard result == SQLITE_DONE else {
            throw PortableStoreBackupError.snapshotFailed(sqliteMessage(from: destinationDatabase))
        }

        let finishResult = sqlite3_backup_finish(backup)
        backupHandle = nil
        guard finishResult == SQLITE_OK else {
            throw PortableStoreBackupError.snapshotFailed(sqliteMessage(from: destinationDatabase))
        }

        // The source store normally uses WAL mode. A single-file export should
        // not require a sidecar WAL/SHM file just to be opened read-only.
        try useDeleteJournalMode(in: destinationDatabase)

        guard sqlite3_close(destinationDatabase) == SQLITE_OK else {
            throw PortableStoreBackupError.snapshotFailed(sqliteMessage(from: destinationDatabase))
        }
        destinationDatabase = nil
        sqlite3_close(sourceDatabase)
        sourceDatabase = nil

        // SQLite may leave an orphaned shared-memory index after transitioning
        // a copied WAL database to DELETE mode. It contains no database pages.
        // Never discard a nonempty WAL or rollback journal to manufacture a
        // single-file backup: such a snapshot must fail instead.
        for suffix in ["-wal", "-journal", "-shm"] {
            let sidecar = URL(fileURLWithPath: destinationURL.path + suffix)
            guard FileManager.default.fileExists(atPath: sidecar.path) else { continue }
            let byteCount = try sidecar.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard suffix == "-shm" || byteCount == 0 else {
                throw PortableStoreBackupError.snapshotFailed("The snapshot still has a nonempty database journal.")
            }
            try FileManager.default.removeItem(at: sidecar)
        }

        let snapshotByteCount = try destinationURL
            .resourceValues(forKeys: [.fileSizeKey])
            .fileSize ?? 0
        guard snapshotByteCount <= maximumByteCount else {
            throw PortableStoreBackupError.storeTooLarge
        }

        try Task.checkCancellation()
        try StoreFileProtectionManager.protectItem(destinationURL)
        succeeded = true
    }

    static func makeStandalone(at url: URL) throws {
        var connection: OpaquePointer?
        defer { if let connection { sqlite3_close(connection) } }
        guard sqlite3_open_v2(url.path, &connection, SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            throw PortableStoreBackupError.invalidStoreFile
        }
        try useDeleteJournalMode(in: connection)
    }

    private static func useDeleteJournalMode(in database: OpaquePointer?) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "PRAGMA journal_mode=DELETE", -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw PortableStoreBackupError.snapshotFailed(sqliteMessage(from: database))
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW,
              let mode = sqlite3_column_text(statement, 0), String(cString: mode) == "delete",
              sqlite3_step(statement) == SQLITE_DONE else {
            throw PortableStoreBackupError.snapshotFailed("The snapshot could not leave WAL journal mode.")
        }
    }

    private static func integerPragma(_ name: String, in database: OpaquePointer?) throws -> Int64 {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "PRAGMA \(name)", -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw PortableStoreBackupError.snapshotFailed(sqliteMessage(from: database))
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else {
            throw PortableStoreBackupError.snapshotFailed(sqliteMessage(from: database))
        }
        return sqlite3_column_int64(statement, 0)
    }

    private static func sqliteMessage(from database: OpaquePointer?) -> String {
        guard let database, let message = sqlite3_errmsg(database) else {
            return "Unknown SQLite error."
        }
        return String(cString: message)
    }
}
