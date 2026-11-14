import Foundation

enum ChatMarkdownImageDownloadError: Error {
    case blockedAddress
    case invalidResponse
    case tooLarge
}

/// Accumulates only an allowed response, with a hard byte limit before every append.
/// A serial delegate queue and the lock also cover cancellation from another executor.
final class ChatMarkdownImageDownload: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let maximumByteCount = 16 * 1_024 * 1_024

    private let lock = NSLock()
    private let limit: Int
    private var continuation: CheckedContinuation<Data, Error>?
    private var session: URLSession?
    private var buffer = Data()
    private var finished = false

    private init(limit: Int) {
        self.limit = limit
    }

    static func data(
        from url: URL,
        maximumByteCount: Int = ChatMarkdownImageDownload.maximumByteCount,
        configuration: URLSessionConfiguration = .ephemeral
    ) async throws -> Data {
        guard ChatMarkdownImageURLPolicy.allows(url) else {
            throw ChatMarkdownImageDownloadError.blockedAddress
        }
        let download = ChatMarkdownImageDownload(limit: max(0, maximumByteCount))
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                download.start(url: url, configuration: configuration, continuation: continuation)
            }
        } onCancel: {
            download.finish(.failure(CancellationError()))
        }
    }

    private func start(
        url: URL,
        configuration: URLSessionConfiguration,
        continuation: CheckedContinuation<Data, Error>
    ) {
        let task: URLSessionDataTask? = lock.withLock {
            guard !finished else { return nil }
            self.continuation = continuation
            // Do not share API cookies, caches, credentials, or trust exceptions with images.
            let configuration = (configuration.copy() as? URLSessionConfiguration) ?? .ephemeral
            configuration.httpCookieStorage = nil
            configuration.httpShouldSetCookies = false
            configuration.urlCredentialStorage = nil
            configuration.urlCache = nil
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            configuration.timeoutIntervalForRequest = 30
            configuration.timeoutIntervalForResource = 60
            let queue = OperationQueue()
            queue.maxConcurrentOperationCount = 1
            queue.qualityOfService = .utility
            let session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
            self.session = session
            return session.dataTask(with: url)
        }
        guard let task else {
            continuation.resume(throwing: CancellationError())
            return
        }
        task.resume()
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let response = response as? HTTPURLResponse,
              (200..<300).contains(response.statusCode),
              let url = response.url, ChatMarkdownImageURLPolicy.allows(url),
              response.mimeType?.lowercased().hasPrefix("image/") == true else {
            completionHandler(.cancel)
            finish(.failure(ChatMarkdownImageDownloadError.invalidResponse))
            return
        }
        guard response.expectedContentLength <= Int64(limit) else {
            completionHandler(.cancel)
            finish(.failure(ChatMarkdownImageDownloadError.tooLarge))
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let exceededLimit = lock.withLock {
            guard !finished else { return false }
            guard data.count <= limit - buffer.count else { return true }
            buffer.append(data)
            return false
        }
        if exceededLimit { finish(.failure(ChatMarkdownImageDownloadError.tooLarge)) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            finish(.failure(error))
        } else {
            let data = lock.withLock { buffer }
            finish(.success(data))
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        // The user approved the displayed destination, not another host or local service.
        completionHandler(nil)
        finish(.failure(ChatMarkdownImageDownloadError.blockedAddress))
    }

    private func finish(_ result: Result<Data, Error>) {
        let pending: (CheckedContinuation<Data, Error>?, URLSession?)? = lock.withLock {
            guard !finished else { return nil }
            finished = true
            let pending = (continuation, session)
            continuation = nil
            session = nil
            buffer.removeAll()
            return pending
        }
        guard let pending else { return }
        pending.1?.invalidateAndCancel()
        pending.0?.resume(with: result)
    }
}
