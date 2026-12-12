import Foundation
import SQLite3

enum PortableStoreBackup {
    static let fileExtension = "frontendai-backup"
    // New backups are self-contained SQLite files. Only the legacy JSON format
    // needs the smaller cap because decoding base64 duplicates its contents in RAM.
    static let maximumStoreByteCount = 1_024 * 1_024 * 1_024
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
        snapshotLiveStore: Bool = false
    ) throws -> URL {
        guard let storeFile = files.first(where: { $0.exists && $0.name == "FrontendAI.store" }) else {
            throw PortableStoreBackupError.noStoreFile
        }
        let fileManager = FileManager.default
        let directory = fileManager.temporaryDirectory
            .appendingPathComponent("FrontendAI-Export-\(UUID().uuidString)", isDirectory: true)
        let destination = directory.appendingPathComponent("FrontendAI.\(fileExtension)")
        do {
            try StoreFileProtectionManager.protectDirectory(directory, excludeFromDeviceBackup: true)
            if snapshotLiveStore {
                try SQLiteStoreSnapshot.writeSnapshot(
                    from: storeFile.url, to: destination, maximumByteCount: maximumStoreByteCount
                )
            } else {
                // Opening a WAL database can change its sidecars. Snapshot a copy
                // so exporting never modifies the saved recovery point.
                let sourceDirectory = directory.appendingPathComponent("Source", isDirectory: true)
                try StoreFileProtectionManager.protectDirectory(sourceDirectory, excludeFromDeviceBackup: true)
                var remainingBytes = maximumStoreByteCount
                for file in files where file.exists && allowedFileNames.contains(file.name) {
                    let copiedBytes = try copyBoundedFile(
                        from: file.url,
                        to: sourceDirectory.appendingPathComponent(file.name),
                        maximumByteCount: remainingBytes
                    )
                    remainingBytes -= copiedBytes
                }
                try SQLiteStoreSnapshot.writeSnapshot(
                    from: sourceDirectory.appendingPathComponent("FrontendAI.store"),
                    to: destination, maximumByteCount: maximumStoreByteCount
                )
                try fileManager.removeItem(at: sourceDirectory)
            }
            try Task.checkCancellation()
            return destination
        } catch {
            try? fileManager.removeItem(at: directory)
            throw error
        }
    }

    static func importBackupFile(
        at url: URL,
        storeURL: URL = StoreRecoveryManager.defaultStoreURL()
    ) throws -> StoreBackupSnapshot {
        let input = try FileHandle(forReadingFrom: url)
        let header: Data
        do {
            header = try input.read(upToCount: 16) ?? Data()
            try input.close()
        } catch {
            try? input.close()
            throw error
        }
        guard header == Data("SQLite format 3\0".utf8) else {
            return try importBackupData(readImportData(from: url), storeURL: storeURL)
        }

        let directory = importedBackupURL(for: storeURL)
        let destination = directory.appendingPathComponent("FrontendAI.store")
        do {
            try StoreFileProtectionManager.protectDirectory(directory, excludeFromDeviceBackup: true)
            try copyBoundedFile(from: url, to: destination, maximumByteCount: maximumStoreByteCount)
            try StoreBackupValidation.validate(destination)
            try Task.checkCancellation()
            return StoreBackupSnapshot(url: directory, files: [StoreRecoveryFileSnapshot(url: destination)])
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    /// Bounded, cancellable disk-to-disk transfer; never materializes the store in memory.
    @discardableResult
    static func copyBoundedFile(from source: URL, to destination: URL, maximumByteCount: Int) throws -> Int {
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
            guard let chunk = try input.read(upToCount: 1_024 * 1_024), !chunk.isEmpty else { break }
            guard chunk.count <= maximumByteCount - written else {
                throw PortableStoreBackupError.storeTooLarge
            }
            try output.write(contentsOf: chunk)
            written += chunk.count
        }
        try output.synchronize()
        try StoreFileProtectionManager.protectItem(destination)
        return written
    }

    // Retained for legacy-format compatibility and its regression fixtures.

    static func makeBackupData(
        from files: [StoreRecoveryFileSnapshot],
        snapshotLiveStore: Bool = false
    ) throws -> Data {
        let existingFiles = files.filter(\.exists)
        guard let storeFile = existingFiles.first(where: { $0.name == "FrontendAI.store" }) else {
            throw PortableStoreBackupError.noStoreFile
        }

        let payloadFiles: [PortableStoreBackupFile]
        if snapshotLiveStore {
            payloadFiles = [
                PortableStoreBackupFile(
                    name: storeFile.name,
                    data: try SQLiteStoreSnapshot.makeSnapshotData(
                        from: storeFile.url,
                        maximumByteCount: maximumDecodedByteCount
                    ),
                    modifiedAt: storeFile.modifiedAt
                )
            ]
        } else {
            let eligibleFiles = existingFiles.filter { allowedFileNames.contains($0.name) }
            let totalFileBytes = eligibleFiles.reduce(Int64(0)) { total, file in
                total + max(0, file.byteCount)
            }
            guard totalFileBytes <= Int64(maximumDecodedByteCount) else {
                throw PortableStoreBackupError.decodedPayloadTooLarge
            }

            payloadFiles = try eligibleFiles
                .map { file in
                    PortableStoreBackupFile(
                        name: file.name,
                        data: try Data(contentsOf: file.url),
                        modifiedAt: file.modifiedAt
                    )
                }
        }

        let totalPayloadBytes = payloadFiles.reduce(into: 0) { total, file in
            total += file.data.count
        }
        guard totalPayloadBytes <= maximumDecodedByteCount else {
            throw PortableStoreBackupError.decodedPayloadTooLarge
        }

        let payload = PortableStoreBackupPayload(
            format: format,
            createdAt: Date(),
            files: payloadFiles
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let encoded = try encoder.encode(payload)
        guard encoded.count <= maximumArchiveByteCount else {
            throw PortableStoreBackupError.archiveTooLarge
        }
        return encoded
    }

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

        let importedBackupURL = importedBackupURL(for: storeURL)

        do {
            try StoreFileProtectionManager.protectDirectory(importedBackupURL, excludeFromDeviceBackup: true)

            for file in payload.files {
                try Task.checkCancellation()
                let destinationURL = importedBackupURL.appendingPathComponent(file.name)
                try file.data.write(to: destinationURL, options: [.atomic])
                try StoreFileProtectionManager.protectItem(destinationURL)
            }
            try StoreBackupValidation.validate(importedBackupURL.appendingPathComponent("FrontendAI.store"))
            try Task.checkCancellation()
        } catch {
            try? FileManager.default.removeItem(at: importedBackupURL)
            throw error
        }

        return StoreBackupSnapshot(
            url: importedBackupURL,
            files: StoreBackupManager.storeFileURLs(for: storeURL)
                .map { importedBackupURL.appendingPathComponent($0.lastPathComponent) }
                .map { StoreRecoveryFileSnapshot(url: $0) }
                .filter(\.exists)
        )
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
            return "This data store exceeds the 1 GB backup limit."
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
