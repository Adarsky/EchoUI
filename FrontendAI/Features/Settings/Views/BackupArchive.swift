import CommonCrypto
import CryptoKit
import Foundation

enum BackupArchiveError: LocalizedError, Equatable {
    case passwordRequired
    case authenticationFailed
    case keyDerivationFailed
    case corrupt

    var errorDescription: String? {
        switch self {
        case .passwordRequired: "Enter the password for this backup."
        case .authenticationFailed: "The password is incorrect or the backup is damaged."
        case .keyDerivationFailed: "Could not create the backup encryption key."
        case .corrupt: "The backup is incomplete, damaged, or contains unexpected files."
        }
    }
}

/// Version 2: magic, mode, 16-byte salt, big-endian UInt32 manifest length,
/// JSON file list, then each file in 1 MiB chunks. The manifest contains
/// 64-bit lengths, so no file content or base64 enters the JSON decoder.
enum BackupArchive {
    static let magic = Data("FrontendAI-BKP2\n".utf8)
    private static let maximumManifestSize = 16 * 1_024 * 1_024
    private static let chunkSize = 1_024 * 1_024

    struct Entry: Codable {
        let path: String
        let size: Int64

        var kind: BackupEncryptionEvent.Kind {
            if path == "FrontendAI.store" { return .database }
            if path == AppBackupFiles.preferencesName { return .preferences }
            if path.hasPrefix("ChatDrafts/") { return .draft }
            return .wallpaper
        }
    }

    static func write(
        from directory: URL, paths: [String], to url: URL, password: String?,
        encryptionEvent: (@Sendable (BackupEncryptionEvent) -> Void)? = nil,
        progress: (@Sendable (Double) -> Void)? = nil
    ) throws {
        let entries = try paths.map { path in
            let file = directory.appendingPathComponent(path)
            let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true, let size = values.fileSize else {
                throw BackupArchiveError.corrupt
            }
            return Entry(path: path, size: Int64(size))
        }
        let total = try validate(entries)
        let report = password == nil ? nil : encryptionEvent
        // Each file ends on a record boundary. Round up per file without
        // adding to a potentially very large file size before division.
        let blockCount = entries.reduce(Int64.zero) { $0 + ($1.size - 1) / Int64(chunkSize) + 1 }
        let manifest = try JSONEncoder().encode(entries)
        guard manifest.count <= maximumManifestSize else { throw PortableStoreBackupError.invalidFileList }
        let salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        var header = magic + Data([password == nil ? 0 : 1]) + salt
        withUnsafeBytes(of: UInt32(manifest.count).bigEndian) { header.append(contentsOf: $0) }
        report?(.derivingKey)
        var records = try Records(header: header, password: password)

        try Task.checkCancellation()
        try Data().write(to: url, options: [.atomic, .completeFileProtection])
        let output = try FileHandle(forWritingTo: url)
        defer { try? output.close() }
        try output.write(contentsOf: header)
        report?(.manifest)
        try records.write(manifest, to: output)
        var transferred: Int64 = 0
        var blockNumber: Int64 = 0
        for entry in entries {
            try Task.checkCancellation()
            let input = try FileHandle(forReadingFrom: directory.appendingPathComponent(entry.path))
            defer { try? input.close() }
            let kind = entry.kind
            try transfer(entry.size, transferred: &transferred, total: total, progress: progress) { count, completed in
                blockNumber += 1
                report?(.block(
                    kind: kind, number: blockNumber, count: blockCount,
                    completedBytes: completed, totalBytes: total
                ))
                try records.write(readExactly(count, from: input), to: output)
            }
            try expectEOF(input)
        }
        if let checksum = records.checksum { try output.write(contentsOf: checksum) }
        try Task.checkCancellation()
        report?(.syncing(count: blockCount, totalBytes: total))
        try output.synchronize()
        try Task.checkCancellation()
        report?(.ready(count: blockCount, totalBytes: total))
    }

    /// The caller owns a new, empty, protected staging directory and only
    /// publishes it after the entire stream and the app store have validated.
    static func unpack(
        at url: URL, into directory: URL, password: String?,
        progress: (@Sendable (Double) -> Void)? = nil
    ) throws {
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        let header = try readExactly(magic.count + 1 + 16 + 4, from: input)
        let length = Int(header.suffix(4).reduce(UInt32.zero) { ($0 << 8) | UInt32($1) })
        guard header.starts(with: magic), (1...maximumManifestSize).contains(length) else {
            throw BackupArchiveError.corrupt
        }
        var records = try Records(header: header, password: password)
        let manifest = try records.read(length, from: input)
        let entries = try JSONDecoder().decode([Entry].self, from: manifest)
        let total = try validate(entries)
        var transferred: Int64 = 0
        for entry in entries {
            try Task.checkCancellation()
            let file = directory.appendingPathComponent(entry.path)
            try StoreFileProtectionManager.protectDirectory(file.deletingLastPathComponent(), excludeFromDeviceBackup: false)
            try Data().write(to: file, options: [.withoutOverwriting, .completeFileProtection])
            let output = try FileHandle(forWritingTo: file)
            defer { try? output.close() }
            try transfer(entry.size, transferred: &transferred, total: total, progress: progress) { count, _ in
                try output.write(contentsOf: records.read(count, from: input))
            }
            try output.synchronize()
        }
        if let checksum = records.checksum, try readExactly(checksum.count, from: input) != checksum {
            throw BackupArchiveError.corrupt
        }
        try expectEOF(input)
    }

    static func validate(_ entries: [Entry]) throws -> Int64 {
        var seen = Set<String>()
        var total: Int64 = 0
        for entry in entries {
            guard entry.size > 0, entry.size <= Int64.max - total,
                  seen.insert(entry.path.lowercased()).inserted,
                  AppBackupFiles.isAllowed(path: entry.path, size: entry.size) else {
                throw BackupArchiveError.corrupt
            }
            total += entry.size
        }
        guard seen.contains("frontendai.store"),
              entries.count == 1 || seen.contains(AppBackupFiles.preferencesName.lowercased()) else {
            throw BackupArchiveError.corrupt
        }
        return total
    }

    private static func transfer(
        _ size: Int64, transferred: inout Int64, total: Int64,
        progress: (@Sendable (Double) -> Void)?, operation: (Int, Int64) throws -> Void
    ) throws {
        var remaining = size
        while remaining > 0 {
            try Task.checkCancellation()
            let count = min(chunkSize, Int(remaining))
            try autoreleasepool { try operation(count, transferred) }
            remaining -= Int64(count)
            transferred += Int64(count)
            progress?(Double(transferred) / Double(total))
        }
    }

    private static func readExactly(_ count: Int, from handle: FileHandle) throws -> Data {
        guard var bytes = try handle.read(upToCount: count), !bytes.isEmpty else { throw BackupArchiveError.corrupt }
        while bytes.count < count {
            try Task.checkCancellation()
            guard let next = try handle.read(upToCount: count - bytes.count), !next.isEmpty else {
                throw BackupArchiveError.corrupt
            }
            bytes.append(next)
        }
        return bytes
    }

    private static func expectEOF(_ input: FileHandle) throws {
        if let extra = try input.read(upToCount: 1), !extra.isEmpty { throw BackupArchiveError.corrupt }
    }

    /// Each backup uses a fresh salt and key. Record 0 authenticates the
    /// manifest (including all expected lengths). A unique 96-bit nonce for
    /// each subsequent record binds order. Every tag also covers the header.
    /// Plain archives instead end with SHA-256 for accidental corruption.
    private struct Records {
        let header: Data
        let key: SymmetricKey?
        var index: UInt64 = 0
        var hash = SHA256()

        init(header: Data, password: String?) throws {
            self.header = header
            switch header[magic.count] {
            case 0:
                guard password == nil else { throw BackupArchiveError.corrupt }
                key = nil
                hash.update(data: header)
            case 1:
                guard let password, !password.isEmpty else { throw BackupArchiveError.passwordRequired }
                key = try Self.deriveKey(password: password, salt: header.dropFirst(magic.count + 1).prefix(16))
            default:
                throw PortableStoreBackupError.unsupportedFormat
            }
        }

        var checksum: Data? { key == nil ? Data(hash.finalize()) : nil }

        mutating func write(_ data: Data, to output: FileHandle) throws {
            if let key {
                let box = try AES.GCM.seal(data, using: key, nonce: nextNonce(), authenticating: header)
                try output.write(contentsOf: box.ciphertext)
                try output.write(contentsOf: box.tag)
            } else {
                hash.update(data: data)
                try output.write(contentsOf: data)
            }
        }

        mutating func read(_ count: Int, from input: FileHandle) throws -> Data {
            let bytes = try readExactly(count, from: input)
            guard let key else {
                hash.update(data: bytes)
                return bytes
            }
            let tag = try readExactly(16, from: input)
            let box = try AES.GCM.SealedBox(nonce: nextNonce(), ciphertext: bytes, tag: tag)
            do {
                return try AES.GCM.open(box, using: key, authenticating: header)
            } catch {
                throw BackupArchiveError.authenticationFailed
            }
        }

        private mutating func nextNonce() throws -> AES.GCM.Nonce {
            var nonce = Data(repeating: 0, count: 4)
            withUnsafeBytes(of: index.bigEndian) { nonce.append(contentsOf: $0) }
            index += 1
            return try AES.GCM.Nonce(data: nonce)
        }

        private static func deriveKey(password: String, salt: Data) throws -> SymmetricKey {
            let password = password.precomposedStringWithCanonicalMapping
            var bytes = [UInt8](repeating: 0, count: 32)
            defer { bytes.withUnsafeMutableBytes { _ = memset_s($0.baseAddress, $0.count, 0, $0.count) } }
            let status = salt.withUnsafeBytes { rawSalt in
                password.withCString { rawPassword in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2), rawPassword, password.utf8.count,
                        rawSalt.bindMemory(to: UInt8.self).baseAddress, rawSalt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600_000, &bytes, 32
                    )
                }
            }
            guard status == kCCSuccess else { throw BackupArchiveError.keyDerivationFailed }
            return SymmetricKey(data: bytes)
        }
    }
}
