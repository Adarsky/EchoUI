import Foundation
import Synchronization

/// One slot per export. Writing thousands of blocks must not enqueue thousands
/// of UI tasks. The terminal reads the most recent event at its own cadence.
final class BackupEncryptionProgress: Sendable {
    let startedAt = Date()
    private let latest = Mutex(Sample())

    struct Sample: Sendable {
        var event: BackupEncryptionEvent = .collecting
        var firstBlockAt: Date?
        var lastBlockAt: Date?
        var finishedAt: Date?

        var blocks: Blocks? {
            switch event {
            case let .block(_, number, count, completed, total):
                Blocks(number: number, count: count, completed: completed, total: total)
            case let .syncing(count, total), let .ready(count, total):
                Blocks(number: count, count: count, completed: total, total: total)
            default:
                nil
            }
        }

        func bytesPerSecond(at date: Date) -> Double? {
            guard let firstBlockAt, let completed = blocks?.completed, completed > 0 else { return nil }
            let duration = (lastBlockAt ?? date).timeIntervalSince(firstBlockAt)
            return duration >= 0.1 ? Double(completed) / duration : nil
        }
    }

    struct Blocks {
        let number: Int64
        let count: Int64
        let completed: Int64
        let total: Int64
        var fraction: Double { Double(completed) / Double(total) }
    }

    func record(_ event: BackupEncryptionEvent) {
        latest.withLock { sample in
            sample.event = event
            switch event {
            case .block where sample.firstBlockAt == nil: sample.firstBlockAt = .now
            case .syncing: sample.lastBlockAt = .now
            case .ready: sample.finishedAt = .now
            default: break
            }
        }
    }

    var sample: Sample { latest.withLock { $0 } }
}
