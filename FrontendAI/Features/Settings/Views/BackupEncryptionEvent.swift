/// Only public categories and counters cross into the progress UI. The
/// manifest is its own stage and does not count as a payload block.
enum BackupEncryptionEvent: Sendable, Equatable {
    enum Kind: Sendable, Equatable {
        case database, preferences, wallpaper, draft
    }

    case collecting
    case snapshot
    case derivingKey
    case manifest
    /// One-based across all files. Completed bytes exclude the current block.
    case block(kind: Kind, number: Int64, count: Int64, completedBytes: Int64, totalBytes: Int64)
    case syncing(count: Int64, totalBytes: Int64)
    case ready(count: Int64, totalBytes: Int64)
}
