import Foundation

enum APIResponseReader {
    static func data(
        for request: URLRequest,
        session: URLSession,
        maximumByteCount: Int
    ) async throws -> (Data, URLResponse) {
        let (stream, response) = try await session.bytes(for: request)
        defer { stream.task.cancel() }
        guard response.expectedContentLength <= Int64(maximumByteCount) else {
            throw APIStreamError.responseTooLarge
        }
        var data = Data()
        data.reserveCapacity(min(maximumByteCount, max(0, Int(response.expectedContentLength))))
        for try await byte in stream {
            try Task.checkCancellation()
            guard data.count < maximumByteCount else { throw APIStreamError.responseTooLarge }
            data.append(byte)
        }
        return (data, response)
    }
}
