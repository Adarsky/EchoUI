import Foundation

enum CacheEstimator {
    static func estimatedByteCount(for history: ChatHistory) -> Int {
        var byteCount = 64
        byteCount += MemoryLayout<UUID>.size
        byteCount += history.storyCover?.count ?? 0
        byteCount += history.storyTitle?.utf8.count ?? 0
        byteCount += history.scenarioPrompt?.utf8.count ?? 0
        byteCount += history.contextMemoryData?.count ?? 0
        byteCount += history.messages.reduce(0) { $0 + estimatedByteCount(for: $1) }
        return byteCount
    }

    private static func estimatedByteCount(for message: ChatMessageEntity) -> Int {
        var byteCount = 64
        byteCount += message.text.utf8.count
        byteCount += message.variantFailureData?.count ?? 0
        byteCount += message.momentDesignData?.count ?? 0
        byteCount += message.attachments.reduce(0) { $0 + $1.byteCount }
        byteCount += MemoryLayout<UUID>.size
        byteCount += MemoryLayout<Int>.size
        byteCount += MemoryLayout<Bool>.size

        if let variants = message.variants {
            byteCount += variants.reduce(0) { $0 + $1.utf8.count }
        }

        return byteCount
    }
}
