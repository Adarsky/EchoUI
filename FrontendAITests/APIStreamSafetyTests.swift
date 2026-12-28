import Foundation
import Testing
@testable import FrontendAI

struct APIStreamSafetyTests {
    @Test(arguments: [APIType.openai, .openrouter], ["provider-error", "error-finish", "top-level-error"])
    func providerErrorsPreservePartialTextAndFail(type: APIType, fixture: String) async throws {
        let session = session()
        defer { session.invalidateAndCancel() }
        var received = ""
        do {
            _ = try await APIService.sendMessage(
                messages: [.init(role: "user", content: "Synthetic prompt")], config: config(type, fixture),
                onStream: { received += $0 }, session: session
            )
            Issue.record("A provider failure was treated as a successful reply")
        } catch let error as APIStreamError {
            guard case .providerFailure(let code) = error else {
                Issue.record("Unexpected stream error: \(error)")
                return
            }
            #expect(received == "Partial answer")
            #expect(code == (fixture == "error-finish" ? nil : 429))
            #expect(!error.localizedDescription.contains("synthetic-private-value"))
            #expect(ChatReplyStreamService.userFacingFailure(from: error).kind ==
                    (fixture == "error-finish" ? .serverUnavailable : .rateLimited))
        }
    }

    @Test(arguments: [APIType.openai, .openrouter], ["unterminated-line", "oversized-reply", "endless-comments", "multiline-event"])
    func resourceBudgetsStopUntrustedStreams(type: APIType, fixture: String) async throws {
        let session = session()
        defer { session.invalidateAndCancel() }
        var limits = APIStreamLimits.standard
        limits.lineBytes = fixture == "unterminated-line" ? 64 : 1_024
        limits.eventBytes = fixture == "multiline-event" ? 64 : 1_024
        limits.responseBytes = fixture == "endless-comments" ? 64 : 8_192
        limits.replyBytes = fixture == "oversized-reply" ? 4 : 1_024
        var received = ""
        do {
            _ = try await APIService.sendMessage(
                messages: [.init(role: "user", content: "Synthetic prompt")], config: config(type, fixture),
                onStream: { received += $0 }, session: session, limits: limits
            )
            Issue.record("The stream exceeded its resource budget")
        } catch let error as APIStreamError {
            #expect(error == .responseTooLarge)
            #expect(received.isEmpty)
        }
    }

    @Test
    func multilineEventCountIsBoundedEvenForEmptyDataLines() throws {
        var limits = APIStreamLimits.standard
        limits.eventLines = 4
        var parser = ServerSentEventParser(limits: limits)
        for _ in 0..<4 { #expect(try parser.consume(line: "data:") == nil) }
        #expect(throws: APIStreamError.responseTooLarge) {
            try parser.consume(line: "data:")
        }
    }

    @Test
    func boundedLineReaderPreservesUnicodeAndAllSSELineEndings() throws {
        var parser = ServerSentEventLineParser(maximumByteCount: 64)
        var lines: [String] = []
        for byte in "data: Привет 👋\r\ndata: next\r\ndata: last\n\nend".utf8 {
            if let line = try parser.consume(byte) { lines.append(line) }
        }
        if let line = parser.finish() { lines.append(line) }
        #expect(lines == ["data: Привет 👋", "data: next", "data: last", "", "end"])
        var events = ServerSentEventParser()
        #expect(try events.consume(line: "\u{FEFF}data: [DONE]") == "[DONE]")
    }

    @Test
    func malformedEventProducesAConfigurationError() async throws {
        let session = session()
        defer { session.invalidateAndCancel() }
        do {
            _ = try await APIService.sendMessage(
                messages: [], config: config(.openrouter, "invalid-json"), session: session
            )
            Issue.record("Invalid JSON was accepted")
        } catch let error as APIStreamError {
            #expect(error == .malformedEvent)
            #expect(ChatReplyStreamService.userFacingFailure(from: error).kind == .configuration)
        }
    }

    @Test
    func terminalEventCancelsAResponseWhoseConnectionStaysOpen() async throws {
        let fixture = "finish-with-open-connection-\(UUID().uuidString)"
        let session = session()
        defer { session.invalidateAndCancel() }
        let reply = try await APIService.sendMessage(messages: [], config: config(.openrouter, fixture), session: session)
        #expect(reply == "Partial answer")
        let deadline = ContinuousClock.now.advanced(by: .seconds(1))
        while !APIStreamSafetyProtocol.state.wasStopped(fixture), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(APIStreamSafetyProtocol.state.wasStopped(fixture))
    }

    @Test(arguments: ["oversized-length", "oversized-chunked"])
    func ordinaryJSONResponsesAreBounded(fixture: String) async throws {
        let session = session()
        defer { session.invalidateAndCancel() }
        let request = URLRequest(url: URL(string: "https://stream-safety.invalid/\(fixture)")!)
        do {
            _ = try await APIResponseReader.data(for: request, session: session, maximumByteCount: 64)
            Issue.record("An oversized response was accepted")
        } catch let error as APIStreamError {
            #expect(error == .responseTooLarge)
        }
    }

    @Test(arguments: [APIType.openai, .openrouter])
    func truncatedAnswerCannotBecomeACompactionCheckpoint(_ type: APIType) async throws {
        let session = session()
        defer { session.invalidateAndCancel() }
        var summaryConfig = config(type, "truncated-summary")
        summaryConfig.summaryOutputLimit = 768
        let normal = try await APIService.sendMessage(messages: [], config: config(type, "truncated-summary"), session: session)
        #expect(normal == "Partial answer")
        await #expect(throws: ChatCompactionError.invalidSummary) {
            try await APIService.sendMessage(messages: [], config: summaryConfig, session: session)
        }
    }

    private func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [APIStreamSafetyProtocol.self]
        return URLSession(configuration: configuration)
    }

    private func config(_ type: APIType, _ fixture: String) -> ServerConfig {
        ServerConfig(type: type, baseURL: "https://stream-safety.invalid/\(fixture)", selectedModel: "test",
                     apiKey: nil, allowInsecureTLS: false, customCACertificateData: nil, thinkingEffort: .none)
    }
}

private final class APIStreamSafetyState: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped: Set<String> = []
    func recordStop(_ fixture: String) { lock.withLock { _ = stopped.insert(fixture) } }
    func wasStopped(_ fixture: String) -> Bool { lock.withLock { stopped.contains(fixture) } }
}

private final class APIStreamSafetyProtocol: URLProtocol {
    static let state = APIStreamSafetyState()
    private var fixture: String { request.url?.pathComponents.dropFirst().first ?? "" }
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "stream-safety.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var headers = ["Content-Type": "text/event-stream"]
        if fixture == "oversized-length" { headers["Content-Length"] = "1000000" }
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let partial = "data: {\"choices\":[{\"index\":0,\"delta\":{\"content\":\"Partial answer\"},\"finish_reason\":null}]}\n\n"
        let body: String
        switch fixture {
        case "truncated-summary":
            body = partial + "data: {\"choices\":[{\"index\":0,\"delta\":{},\"finish_reason\":\"length\"}]}\n\n"
        case "provider-error":
            body = partial + "data: {\"error\":{\"code\":429,\"message\":\"synthetic-private-value\"},\"choices\":[{\"index\":0,\"delta\":{},\"finish_reason\":\"error\"}]}\n\ndata: [DONE]\n\n"
        case "error-finish":
            body = partial + "data: {\"choices\":[{\"index\":0,\"delta\":{},\"finish_reason\":\"error\"}]}\n\n"
        case "top-level-error":
            body = partial + "data: {\"error\":{\"code\":429,\"message\":\"synthetic-private-value\"}}\n\ndata: [DONE]\n\n"
        case "unterminated-line", "oversized-length", "oversized-chunked":
            body = String(repeating: "x", count: 128)
        case "oversized-reply":
            body = partial + "data: [DONE]\n\n"
        case "endless-comments":
            body = String(repeating: ":ping\n", count: 30)
        case "multiline-event":
            body = String(repeating: "data: not-json\n", count: 20)
        case "invalid-json":
            body = "data: not-json\n\n"
        default:
            body = partial + "data: [DONE]\n\n"
        }
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        if !fixture.hasPrefix("finish-with-open-connection") { client?.urlProtocolDidFinishLoading(self) }
    }

    override func stopLoading() { Self.state.recordStop(fixture) }
}
