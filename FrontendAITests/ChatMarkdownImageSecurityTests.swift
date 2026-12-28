import Foundation
import SwiftUI
import Testing
@testable import FrontendAI

@Suite(.serialized)
struct ChatMarkdownImageSecurityTests {
    @Test(arguments: [
        "http://example.com/image.png", "https://127.0.0.1/a", "https://127.1/a",
        "https://2130706433/a", "https://[::1]/a", "https://192.168.1.2/a",
        "https://router.local/a", "https://localhost/a", "https://host.internal/a",
        "https://host.home.arpa/a", "https://example.com:8443/a", "https://user:pass@example.com/a"
    ])
    func blocksImplicitCredentialsLocalDestinationsAndInsecureTransport(_ address: String) throws {
        #expect(!ChatMarkdownImageURLPolicy.allows(try #require(URL(string: address))))
    }

    @Test
    func permitsPublicHTTPSNamesAndStandardPort() throws {
        #expect(ChatMarkdownImageURLPolicy.allows(try #require(URL(string: "https://cdn.example.com/image.png"))))
        #expect(ChatMarkdownImageURLPolicy.allows(try #require(URL(string: "https://example.com:443/image.png"))))
    }

    @Test @MainActor
    func displayingAnImageDoesNotStartANetworkRequest() async throws {
        URLProtocol.registerClass(ImageSecurityFixtureProtocol.self)
        defer { URLProtocol.unregisterClass(ImageSecurityFixtureProtocol.self) }
        let token = UUID().uuidString
        let url = try #require(URL(string: "https://image-fixture.invalid/\(token)/header"))
        var appeared = false
        let host = UIHostingController(rootView:
            ChatMarkdownImageView(url: url, alternative: "Private image")
                .onAppear { appeared = true }
        )
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 800)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true; window.rootViewController = nil }
        host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        #expect(appeared)
        #expect(ImageSecurityFixtureProtocol.stats.snapshot(token).requests == 0)
    }

    @Test @MainActor
    func cachedImageLookupRestoresCompletedImagesWithoutDownloading() async throws {
        let stats = ImageSecurityFixtureStats()
        let token = UUID().uuidString
        let data = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).pngData { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        }
        let loader = ChatMarkdownImageLoader(download: { _ in
            stats.started(token)
            return data
        })
        let url = try #require(URL(string: "https://images.example.com/cached.png"))
        let missingURL = try #require(URL(string: "https://images.example.com/missing.png"))

        #expect(await loader.cachedImage(at: url) == nil)
        #expect(stats.snapshot(token).requests == 0)
        let loaded = try #require(try await loader.image(at: url))
        #expect(await loader.cachedImage(at: url) === loaded)
        #expect(await loader.cachedImage(at: missingURL) == nil)
        #expect(stats.snapshot(token).requests == 1)
    }

    @Test(arguments: ["header", "chunked"])
    func oversizedImageIsCancelledBeforeTheWholeBody(_ mode: String) async throws {
        let token = UUID().uuidString
        let url = try #require(URL(string: "https://image-fixture.invalid/\(token)/\(mode)"))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ImageSecurityFixtureProtocol.self]
        do {
            _ = try await ChatMarkdownImageDownload.data(from: url, configuration: configuration)
            Issue.record("An oversized image was accepted")
        } catch ChatMarkdownImageDownloadError.tooLarge { }
        let snapshot = ImageSecurityFixtureProtocol.stats.snapshot(token)
        #expect(snapshot.requests == 1)
        #expect(snapshot.bytesSent < 20 * 1_024 * 1_024)
    }

    @Test
    func cancellationReleasesActiveAndQueuedDownloadSlots() async throws {
        let fixture = ImageConcurrencyFixture()
        let loader = ChatMarkdownImageLoader(download: { try await fixture.download($0) })
        let urls = (0..<4).map { URL(string: "https://images.example.com/\($0).png")! }
        let first = Task { try await loader.image(at: urls[0]) }
        let second = Task { try await loader.image(at: urls[1]) }
        let third = Task { try await loader.image(at: urls[2]) }
        for _ in 0..<100 {
            if await fixture.started == 2 { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await fixture.started == 2)
        // Cancel all including the queued request; a subsequent load must still run.
        third.cancel()
        first.cancel()
        second.cancel()
        _ = try? await first.value
        _ = try? await second.value
        _ = try? await third.value
        await fixture.finishQuickly()
        _ = try await loader.image(at: urls[3])
        #expect(await fixture.maximumActive <= 2)
        #expect(await fixture.active == 0)
    }

    @Test
    func redirectsAreRejectedBeforeFollowingTheDestination() async throws {
        let token = UUID().uuidString
        let url = try #require(URL(string: "https://image-fixture.invalid/\(token)/redirect"))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ImageSecurityFixtureProtocol.self]
        do {
            _ = try await ChatMarkdownImageDownload.data(from: url, configuration: configuration)
            Issue.record("An image redirect was followed")
        } catch ChatMarkdownImageDownloadError.blockedAddress { }
        #expect(ImageSecurityFixtureProtocol.stats.snapshot(token).requests == 1)
    }
}

private actor ImageConcurrencyFixture {
    private(set) var started = 0
    private(set) var active = 0
    private(set) var maximumActive = 0
    private var quick = false

    func finishQuickly() { quick = true }

    func download(_ url: URL) async throws -> Data {
        started += 1
        active += 1
        maximumActive = max(maximumActive, active)
        defer { active -= 1 }
        try await Task.sleep(for: quick ? .milliseconds(1) : .seconds(5))
        return Data()
    }
}

private final class ImageSecurityFixtureStats: @unchecked Sendable {
    struct Snapshot {
        var requests = 0
        var bytesSent = 0
    }
    private let lock = NSLock()
    private var values: [String: Snapshot] = [:]
    func started(_ token: String) { lock.withLock { values[token, default: Snapshot()].requests += 1 } }
    func sent(_ bytes: Int, token: String) { lock.withLock { values[token, default: Snapshot()].bytesSent += bytes } }
    func snapshot(_ token: String) -> Snapshot { lock.withLock { values[token, default: Snapshot()] } }
}

private final class ImageSecurityFixtureProtocol: URLProtocol {
    static let stats = ImageSecurityFixtureStats()
    private let lock = NSLock()
    private var loadingTask: Task<Void, Never>?
    private var stopped = false

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "image-fixture.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let token = url.pathComponents[1]
        Self.stats.started(token)
        if url.lastPathComponent == "redirect" {
            let destination = url.deletingLastPathComponent().appendingPathComponent("redirect-target")
            guard let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: ["Location": destination.absoluteString]) else { return }
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: destination), redirectResponse: response)
            return
        }
        var headers = ["Content-Type": "image/png"]
        if url.lastPathComponent == "header" { headers["Content-Length"] = "20971520" }
        guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let task = Task { [weak self] in
            guard let self else { return }
            let block = Data(repeating: 0, count: 1_024 * 1_024)
            for _ in 0..<20 {
                do { try await Task.sleep(for: .milliseconds(10)) } catch { return }
                guard !self.lock.withLock({ self.stopped }) else { return }
                Self.stats.sent(block.count, token: token)
                self.client?.urlProtocol(self, didLoad: block)
            }
            self.client?.urlProtocolDidFinishLoading(self)
        }
        let shouldCancel = lock.withLock {
            self.loadingTask = task
            return stopped
        }
        if shouldCancel { task.cancel() }
    }

    override func stopLoading() {
        let task = lock.withLock {
            stopped = true
            return self.loadingTask
        }
        task?.cancel()
    }
}
