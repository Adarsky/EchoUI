import Foundation

// MARK: - Stream chunk model
struct OpenAIStreamChunk: Codable {
    struct Choice: Codable {
        struct Delta: Codable {
            let role: String?
            let content: String?
        }
        let delta: Delta
        let index: Int
        let finish_reason: String?
    }
    let choices: [Choice]
}

struct ServerSentEventParser {
    private var dataLines: [String] = []
    private var bufferedBytes = 0
    private var isFirstLine = true
    private let limits: APIStreamLimits

    init(limits: APIStreamLimits = .standard) {
        self.limits = limits
    }

    mutating func consume(line: String) throws -> String? {
        var normalizedLine = line.last == "\r" ? String(line.dropLast()) : line
        if isFirstLine {
            isFirstLine = false
            if normalizedLine.hasPrefix("\u{FEFF}") { normalizedLine.removeFirst() }
        }

        if normalizedLine.isEmpty {
            return finishEvent()
        }
        if normalizedLine.hasPrefix(":") {
            return nil
        }

        let field: Substring
        var value: Substring
        if let colonIndex = normalizedLine.firstIndex(of: ":") {
            field = normalizedLine[..<colonIndex]
            value = normalizedLine[normalizedLine.index(after: colonIndex)...]
            if value.first == " " {
                value = value.dropFirst()
            }
        } else {
            field = Substring(normalizedLine)
            value = ""
        }

        if field == "data" {
            let addedBytes = value.utf8.count + (dataLines.isEmpty ? 0 : 1)
            guard dataLines.count < limits.eventLines,
                  addedBytes <= limits.eventBytes - bufferedBytes else {
                throw APIStreamError.responseTooLarge
            }
            bufferedBytes += addedBytes
            dataLines.append(String(value))
            // Support providers omitting blank separators without reparsing a
            // growing, incomplete multiline event on every line (quadratic work).
            if dataLines.count == 1, isCompleteStreamingEvent(String(value)) {
                return finishEvent()
            }
        }
        return nil
    }

    mutating func finish() -> String? {
        finishEvent()
    }

    private mutating func finishEvent() -> String? {
        guard !dataLines.isEmpty else { return nil }
        defer {
            dataLines.removeAll(keepingCapacity: true)
            bufferedBytes = 0
        }
        return dataLines.joined(separator: "\n")
    }

    private func isCompleteStreamingEvent(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "[DONE]" { return true }
        guard let data = trimmed.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              object is [String: Any] else {
            return false
        }
        return true
    }
}

// MARK: - Snapshot of APIServer (safe to send to async contexts)
struct ServerConfig: Sendable {
    let type: APIType
    let baseURL: String
    let selectedModel: String
    let apiKey: String?
    let allowInsecureTLS: Bool
    let customCACertificateData: Data?
    let thinkingEffort: APIThinkingEffort
}

extension ServerConfig {
    var tlsPolicy: TLSPolicy {
        TLSPolicy(
            allowInsecureTLS: allowInsecureTLS,
            customCACertificateData: customCACertificateData
        )
    }
}

// MARK: - API Service
actor APIService {

    static func sendMessage(
        messages: [ChatPayloadMessage],
        config: ServerConfig,
        onStream: ((String) -> Void)? = nil,
        session: URLSession? = nil,
        limits: APIStreamLimits = .standard
    ) async throws -> String {
        switch config.type {
        case .openai:
            return try await sendToOpenAI(messages: messages, config: config, onStream: onStream, session: session, limits: limits)
        case .openrouter:
            return try await sendToOpenRouter(messages: messages, config: config, onStream: onStream, session: session, limits: limits)
        }
    }

    private static func sendToOpenAI(
        messages: [ChatPayloadMessage],
        config: ServerConfig,
        onStream: ((String) -> Void)? = nil,
        session: URLSession? = nil,
        limits: APIStreamLimits = .standard
    ) async throws -> String {
        let body = makeOpenAIRequestBody(messages: messages, config: config)

        let endpoint = APIType.openai.endpoint(baseURL: config.baseURL, path: "chat/completions")
        guard let url = URL(string: endpoint) else {
            throw NSError(domain: "APIService", code: -1000,
                          userInfo: [NSLocalizedDescriptionKey: "Invalid OpenAI URL: \(endpoint)"])
        }
        guard APIType.openai.isSecureTransportURL(url, baseURL: config.baseURL) else {
            throw NSError(domain: "APIService", code: -1001,
                          userInfo: [NSLocalizedDescriptionKey: "Official OpenAI endpoints must use HTTPS."])
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        request.addValue("text/event-stream", forHTTPHeaderField: "Accept")

        if let bearerToken = APIAuthorization.bearerHeaderValue(apiKey: config.apiKey, for: url) {
            request.addValue(bearerToken, forHTTPHeaderField: "Authorization")
        }

        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        try Task.checkCancellation()
        let requestSession = session ?? TLSSessionFactory.makeSession(policy: config.tlsPolicy)
        defer { if session == nil { requestSession.finishTasksAndInvalidate() } }
        let (stream, response) = try await requestSession.bytes(for: request)
        defer { stream.task.cancel() }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw NSError(domain: "APIService", code: -1003,
                          userInfo: [NSLocalizedDescriptionKey: "Invalid response code"])
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw APIStreamError.providerFailure(statusCode: httpResponse.statusCode)
        }

        var finalResultParts: [String] = []
        var replyBytes = 0
        try await readEvents(from: stream, limits: limits) { eventData in
            try appendOpenAIEvent(eventData, to: &finalResultParts, onStream: onStream,
                                  replyByteCount: &replyBytes, maximumReplyBytes: limits.replyBytes)
        }
        return finalResultParts.joined()
    }

    private static func sendToOpenRouter(
        messages: [ChatPayloadMessage],
        config: ServerConfig,
        onStream: ((String) -> Void)? = nil,
        session: URLSession? = nil,
        limits: APIStreamLimits = .standard
    ) async throws -> String {
        let body = makeOpenRouterRequestBody(messages: messages, config: config)

        let endpoint = APIType.openrouter.endpoint(baseURL: config.baseURL, path: "chat/completions")
        guard let url = URL(string: endpoint) else {
            throw NSError(domain: "APIService", code: -1000,
                          userInfo: [NSLocalizedDescriptionKey: "Invalid OpenRouter URL: \(endpoint)"])
        }
        guard APIType.openrouter.isSecureTransportURL(url, baseURL: config.baseURL) else {
            throw NSError(domain: "APIService", code: -1001,
                          userInfo: [NSLocalizedDescriptionKey: "Official OpenRouter endpoints must use HTTPS."])
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        request.addValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.applyOpenRouterAttributionHeaders()
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        
        if let bearerToken = APIAuthorization.bearerHeaderValue(apiKey: config.apiKey, for: url) {
            request.addValue(bearerToken, forHTTPHeaderField: "Authorization")
        }

        try Task.checkCancellation()
        let requestSession = session ?? TLSSessionFactory.makeSession(policy: config.tlsPolicy)
        defer { if session == nil { requestSession.finishTasksAndInvalidate() } }
        let (stream, response) = try await requestSession.bytes(for: request)
        defer { stream.task.cancel() }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw NSError(domain: "APIService", code: -1002,
                          userInfo: [NSLocalizedDescriptionKey: "Invalid response type"])
        }

        guard (200..<300).contains(httpResponse.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            #if DEBUG
            print("OpenRouter request failed with HTTP \(code)")
            #endif
            throw NSError(domain: "APIService", code: -1003,
                          userInfo: [NSLocalizedDescriptionKey: userFacingHTTPErrorMessage(statusCode: code)])
        }

        var finalResultParts: [String] = []
        var injectedThinkingOpened = false
        var injectedThinkingClosed = false
        var replyBytes = 0
        try await readEvents(from: stream, limits: limits) { eventData in
            try appendOpenRouterEvent(
                eventData, to: &finalResultParts,
                thinkingOpened: &injectedThinkingOpened, thinkingClosed: &injectedThinkingClosed,
                onStream: onStream, replyByteCount: &replyBytes, maximumReplyBytes: limits.replyBytes
            )
        }
        return finalResultParts.joined()
    }

    private static func readEvents(
        from stream: URLSession.AsyncBytes,
        limits: APIStreamLimits,
        consume: (String) throws -> Bool
    ) async throws {
        var lines = ServerSentEventLineParser(maximumByteCount: limits.lineBytes)
        var events = ServerSentEventParser(limits: limits)
        var receivedBytes = 0
        for try await byte in stream {
            try Task.checkCancellation()
            guard receivedBytes < limits.responseBytes else { throw APIStreamError.responseTooLarge }
            receivedBytes += 1
            if let line = try lines.consume(byte),
               let event = try events.consume(line: line), try consume(event) { return }
        }
        try Task.checkCancellation()
        if let line = lines.finish(), let event = try events.consume(line: line), try consume(event) { return }
        if let event = events.finish(), try consume(event) { return }
        throw APIStreamError.incompleteStream
    }

    static func makeOpenAIRequestBody(
        messages: [ChatPayloadMessage],
        config: ServerConfig
    ) -> [String: Any] {
        var body: [String: Any] = [
            "model": config.selectedModel,
            "messages": requestMessages(from: messages),
            "stream": true
        ]

        if let isEnabled = config.thinkingEffort.thinkingEnabledValue {
            body["enable_thinking"] = isEnabled
        } else if let effort = config.thinkingEffort.reasoningEffortValue {
            body["reasoning_effort"] = effort
        }

        return body
    }

    static func makeOpenRouterRequestBody(
        messages: [ChatPayloadMessage],
        config: ServerConfig
    ) -> [String: Any] {
        var body: [String: Any] = [
            "model": config.selectedModel,
            "messages": requestMessages(from: messages),
            "stream": true,
            "include_reasoning": true,
            "temperature": 0.9
        ]

        if let isEnabled = config.thinkingEffort.thinkingEnabledValue {
            body["reasoning"] = ["enabled": isEnabled]
        } else if let effort = config.thinkingEffort.reasoningEffortValue {
            body["reasoning"] = ["effort": effort]
        }

        return body
    }

    private static func requestMessages(from messages: [ChatPayloadMessage]) -> [[String: String]] {
        messages.compactMap { message in
            guard !message.role.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            return ["role": message.role, "content": message.content]
        }
    }

    private static func userFacingHTTPErrorMessage(statusCode: Int) -> String {
        switch statusCode {
        case 401, 403:
            return "Authentication failed. Check your API key and permissions."
        case 404:
            return "API endpoint was not found. Verify the base URL."
        case 408, 504:
            return "The server timed out. Please try again."
        case 429:
            return "Rate limit reached. Please retry in a moment."
        case 500...599:
            return "Server unavailable right now. Please try again later."
        case 400...499:
            return "Request rejected by the API (HTTP \(statusCode))."
        default:
            return "Request failed (HTTP \(statusCode))."
        }
    }

    static func appendOpenAIEvent(
        _ eventData: String,
        to resultParts: inout [String],
        onStream: ((String) -> Void)?
    ) throws -> Bool {
        var replyBytes = resultParts.reduce(0) { $0 + $1.utf8.count }
        return try appendOpenAIEvent(eventData, to: &resultParts, onStream: onStream,
                                     replyByteCount: &replyBytes, maximumReplyBytes: APIStreamLimits.standard.replyBytes)
    }

    private static func appendOpenAIEvent(
        _ eventData: String,
        to resultParts: inout [String],
        onStream: ((String) -> Void)?,
        replyByteCount: inout Int,
        maximumReplyBytes: Int
    ) throws -> Bool {
        let normalized = eventData.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized == "[DONE]" { return true }
        if normalized.isEmpty { return false }
        try validateEvent(normalized)

        guard
            let jsonData = normalized.data(using: .utf8),
            let chunk = try? JSONDecoder().decode(OpenAIStreamChunk.self, from: jsonData),
            let choice = chunk.choices.first
        else {
            return false
        }

        if let content = choice.delta.content, !content.isEmpty {
            try accountForReply(content, byteCount: &replyByteCount, maximumByteCount: maximumReplyBytes)
            resultParts.append(content)
            onStream?(content)
        }
        return choice.finish_reason != nil
    }

    static func appendOpenRouterEvent(
        _ eventData: String,
        to resultParts: inout [String],
        thinkingOpened: inout Bool,
        thinkingClosed: inout Bool,
        onStream: ((String) -> Void)?
    ) throws -> Bool {
        var replyBytes = resultParts.reduce(0) { $0 + $1.utf8.count }
        return try appendOpenRouterEvent(
            eventData, to: &resultParts, thinkingOpened: &thinkingOpened, thinkingClosed: &thinkingClosed,
            onStream: onStream, replyByteCount: &replyBytes, maximumReplyBytes: APIStreamLimits.standard.replyBytes
        )
    }

    private static func appendOpenRouterEvent(
        _ eventData: String,
        to resultParts: inout [String],
        thinkingOpened: inout Bool,
        thinkingClosed: inout Bool,
        onStream: ((String) -> Void)?,
        replyByteCount: inout Int,
        maximumReplyBytes: Int
    ) throws -> Bool {
        let normalized = eventData.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized == "[DONE]" { return true }
        if normalized.isEmpty { return false }
        try validateEvent(normalized)
        guard let jsonData = normalized.data(using: .utf8) else { return false }

        let parsed = parseOpenRouterStreamDelta(from: jsonData)
        if !parsed.reasoning.isEmpty {
            if !thinkingOpened {
                try accountForReply("<think>", byteCount: &replyByteCount, maximumByteCount: maximumReplyBytes)
                resultParts.append("<think>")
                onStream?("<think>")
                thinkingOpened = true
            }
            for reasoningChunk in parsed.reasoning {
                try accountForReply(reasoningChunk, byteCount: &replyByteCount, maximumByteCount: maximumReplyBytes)
                resultParts.append(reasoningChunk)
                onStream?(reasoningChunk)
            }
        }

        if !parsed.content.isEmpty {
            if thinkingOpened && !thinkingClosed {
                try accountForReply("</think>", byteCount: &replyByteCount, maximumByteCount: maximumReplyBytes)
                resultParts.append("</think>")
                onStream?("</think>")
                thinkingClosed = true
            }
            for contentChunk in parsed.content {
                try accountForReply(contentChunk, byteCount: &replyByteCount, maximumByteCount: maximumReplyBytes)
                resultParts.append(contentChunk)
                onStream?(contentChunk)
            }
        }

        if parsed.didFinish && thinkingOpened && !thinkingClosed {
            try accountForReply("</think>", byteCount: &replyByteCount, maximumByteCount: maximumReplyBytes)
            resultParts.append("</think>")
            onStream?("</think>")
            thinkingClosed = true
        }
        return parsed.didFinish
    }

    private static func accountForReply(_ content: String, byteCount: inout Int, maximumByteCount: Int) throws {
        let addedBytes = content.utf8.count
        guard addedBytes <= maximumByteCount - byteCount else { throw APIStreamError.responseTooLarge }
        byteCount += addedBytes
    }

    private static func validateEvent(_ event: String) throws {
        guard let data = event.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw APIStreamError.malformedEvent
        }
        let choices = root["choices"] as? [[String: Any]] ?? []
        let hasError = root["error"].map { !($0 is NSNull) } ?? false
        guard hasError || choices.contains(where: { ($0["finish_reason"] as? String) == "error" }) else { return }
        let error = root["error"] as? [String: Any]
        let statusCode = (error?["code"] as? Int) ?? (error?["code"] as? String).flatMap(Int.init)
        // Server messages may contain reflected prompts or credentials. Only
        // propagate the status category, never the untrusted error body.
        throw APIStreamError.providerFailure(statusCode: statusCode)
    }

    private static func parseOpenRouterStreamDelta(from data: Data) -> (content: [String], reasoning: [String], didFinish: Bool) {
        guard
            let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let choices = root["choices"] as? [[String: Any]]
        else {
            if let chunk = try? JSONDecoder().decode(OpenAIStreamChunk.self, from: data),
               let content = chunk.choices.first?.delta.content, !content.isEmpty {
                return ([content], [], false)
            }
            return ([], [], false)
        }

        var contentParts: [String] = []
        var reasoningParts: [String] = []
        var didFinish = false

        for choice in choices {
            if choice["finish_reason"] is String {
                didFinish = true
            }

            guard let delta = choice["delta"] as? [String: Any] else { continue }

            if let content = delta["content"] {
                contentParts.append(contentsOf: stringParts(from: content))
            }

            // Some providers expose both keys simultaneously with overlapping text.
            // Prefer the direct `reasoning` payload and only fallback to details.
            if let reasoning = delta["reasoning"] {
                reasoningParts.append(contentsOf: stringParts(from: reasoning))
            } else if let reasoningDetails = delta["reasoning_details"] {
                reasoningParts.append(contentsOf: stringParts(from: reasoningDetails))
            }
        }

        return (deduplicatedAdjacent(parts: contentParts), deduplicatedAdjacent(parts: reasoningParts), didFinish)
    }

    private static func stringParts(from value: Any) -> [String] {
        if let string = value as? String {
            return string.isEmpty ? [] : [string]
        }

        if let array = value as? [Any] {
            return array.flatMap { stringParts(from: $0) }
        }

        if let dict = value as? [String: Any] {
            // Preserve one canonical textual field to avoid duplicate echoes.
            if let text = dict["text"] as? String, !text.isEmpty {
                return [text]
            }
            if let content = dict["content"] {
                return stringParts(from: content)
            }
            if let reasoning = dict["reasoning"] {
                return stringParts(from: reasoning)
            }
            if let token = dict["token"] as? String, !token.isEmpty {
                return [token]
            }
        }

        return []
    }

    private static func deduplicatedAdjacent(parts: [String]) -> [String] {
        guard !parts.isEmpty else { return [] }

        var result: [String] = []
        result.reserveCapacity(parts.count)

        for part in parts where !part.isEmpty {
            if result.last == part { continue }
            result.append(part)
        }

        return result
    }
}

// MARK: - Response Models
struct OpenAIResponse: Codable {
    struct Choice: Codable {
        struct Message: Codable {
            let role: String
            let content: String
        }
        let index: Int
        let message: Message
        let finish_reason: String
    }

    struct Usage: Codable {
        let prompt_tokens: Int
        let completion_tokens: Int
        let total_tokens: Int
    }

    let id: String
    let object: String
    let created: Int
    let choices: [Choice]
    let usage: Usage
}
