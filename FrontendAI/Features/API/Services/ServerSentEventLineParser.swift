import Foundation

/// AsyncBytes.lines can buffer an unlimited line before its caller sees it.
/// Decode bounded UTF-8 lines here instead, including CR, LF, and CRLF endings.
struct ServerSentEventLineParser {
    private var bytes: [UInt8] = []
    private var skipsLineFeed = false
    private let maximumByteCount: Int

    init(maximumByteCount: Int) {
        self.maximumByteCount = maximumByteCount
    }

    mutating func consume(_ byte: UInt8) throws -> String? {
        if skipsLineFeed {
            skipsLineFeed = false
            if byte == 10 { return nil }
        }
        if byte == 10 || byte == 13 {
            skipsLineFeed = byte == 13
            let line = String(decoding: bytes, as: UTF8.self)
            bytes.removeAll(keepingCapacity: true)
            return line
        }
        guard bytes.count < maximumByteCount else { throw APIStreamError.responseTooLarge }
        bytes.append(byte)
        return nil
    }

    mutating func finish() -> String? {
        guard !bytes.isEmpty else { return nil }
        defer { bytes.removeAll(keepingCapacity: true) }
        return String(decoding: bytes, as: UTF8.self)
    }
}
