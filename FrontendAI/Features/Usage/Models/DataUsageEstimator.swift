import Foundation

enum DataUsageEstimator {
    static func estimatedTrafficByteCount(for message: ChatMessageEntity) -> Int {
        let files = message.attachments.reduce(0) { $0 + ($1.kind == .text ? $1.byteCount : 4 * (($1.byteCount + 2) / 3)) }
        return message.usageTexts.reduce(512 + files) { $0 + $1.utf8.count }
    }
}
