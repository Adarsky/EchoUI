import Foundation
import ImageIO
import UIKit

/// Decode a thumbnail off the main actor; never upload a full-resolution source to the GPU.
actor ChatMarkdownImageLoader {
    static let shared = ChatMarkdownImageLoader()
    private let cache = NSCache<NSURL, UIImage>()
    private let download: @Sendable (URL) async throws -> Data
    private var activeDownloads = 0
    private var waitingDownloads: [(UUID, CheckedContinuation<Void, Error>)] = []

    init(download: @escaping @Sendable (URL) async throws -> Data = {
        try await ChatMarkdownImageDownload.data(from: $0)
    }) {
        self.download = download
        cache.totalCostLimit = 24 * 1_024 * 1_024
        cache.countLimit = 24
    }

    /// Restore an already loaded image without starting a download.
    func cachedImage(at url: URL) -> UIImage? {
        cache.object(forKey: url as NSURL)
    }

    func image(at url: URL) async throws -> UIImage? {
        guard ChatMarkdownImageURLPolicy.allows(url) else {
            throw ChatMarkdownImageDownloadError.blockedAddress
        }
        if let cached = cache.object(forKey: url as NSURL) { return cached }
        try await acquireDownloadSlot()
        defer { releaseDownloadSlot() }
        try Task.checkCancellation()
        if let cached = cache.object(forKey: url as NSURL) { return cached }
        let data = try await download(url)
        try Task.checkCancellation()
        guard
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1_200,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { return nil }
        let image = UIImage(cgImage: thumbnail)
        cache.setObject(image, forKey: url as NSURL, cost: thumbnail.bytesPerRow * thumbnail.height)
        return image
    }

    private func acquireDownloadSlot() async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                if activeDownloads < 2 {
                    activeDownloads += 1
                    continuation.resume()
                } else {
                    waitingDownloads.append((id, continuation))
                }
            }
        } onCancel: {
            Task { await self.cancelWaitingDownload(id) }
        }
    }

    private func releaseDownloadSlot() {
        if waitingDownloads.isEmpty {
            activeDownloads -= 1
        } else {
            waitingDownloads.removeFirst().1.resume()
        }
    }

    private func cancelWaitingDownload(_ id: UUID) {
        guard let index = waitingDownloads.firstIndex(where: { $0.0 == id }) else { return }
        waitingDownloads.remove(at: index).1.resume(throwing: CancellationError())
    }
}
