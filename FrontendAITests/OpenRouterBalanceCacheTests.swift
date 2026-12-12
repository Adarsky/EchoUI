import Foundation
import Testing
@testable import FrontendAI

@MainActor
struct OpenRouterBalanceCacheTests {
    @Test
    func reopeningUsesRecentBalanceAndRefreshesAfterFiveMinutes() async {
        let cache = OpenRouterBalanceCache()
        let serverID = UUID()
        let record = cache.record(serverID: serverID, baseURL: endpoint, apiKey: "first", tlsPolicy: .strict)
        var date = Date(timeIntervalSinceReferenceDate: 100)
        var requests = 0
        let fetch = {
            requests += 1
            return self.snapshot(balance: Double(requests))
        }

        await record.refresh(now: { date }, fetch: fetch)
        let firstCheck = record.lastUpdated
        #expect(firstCheck == date)

        date.addTimeInterval(299)
        let reopened = cache.record(serverID: serverID, baseURL: endpoint, apiKey: "first", tlsPolicy: .strict)
        await reopened.refresh(now: { date }, fetch: fetch)
        #expect(requests == 1)
        #expect(reopened.refreshRevision == 1)
        #expect(reopened.snapshot?.balance == 1)
        #expect(reopened.lastUpdated == firstCheck)

        date.addTimeInterval(2)
        await reopened.refresh(now: { date }, fetch: fetch)
        #expect(requests == 2)
        #expect(reopened.snapshot?.balance == 2)
        #expect(reopened.lastUpdated == date)

        await reopened.refresh(force: true, now: { date }, fetch: fetch)
        #expect(requests == 3)
        #expect(reopened.refreshRevision == 3)
    }

    @Test
    func refreshingAnUnchangedBalanceStartsANewCounterCycle() async {
        let record = makeRecord()
        let instant = Date.now
        let fetch = { self.snapshot(balance: 3.91) }
        await record.refresh(now: { instant }, fetch: fetch)
        let firstRevision = record.refreshRevision

        await record.refresh(force: true, now: { instant }, fetch: fetch)
        #expect(record.snapshot?.balance == 3.91)
        #expect(record.lastUpdated == instant)
        #expect(record.refreshRevision == firstRevision + 1)
    }

    @Test
    func credentialEndpointAndTLSChangesCannotReuseThePreviousBalance() async {
        let cache = OpenRouterBalanceCache()
        let serverID = UUID()
        let record = cache.record(serverID: serverID, baseURL: endpoint, apiKey: "first", tlsPolicy: .strict)
        await record.refresh { self.snapshot(balance: 27) }

        let newKey = cache.record(serverID: serverID, baseURL: endpoint, apiKey: "second", tlsPolicy: .strict)
        #expect(newKey.snapshot == nil)
        await newKey.refresh { self.snapshot(balance: 12) }
        #expect(newKey.snapshot?.balance == 12)

        let newEndpoint = "https://other.invalid"
        let newHost = cache.record(serverID: serverID, baseURL: newEndpoint, apiKey: "second", tlsPolicy: .strict)
        #expect(newHost.snapshot == nil)
        await newHost.refresh { self.snapshot(balance: 5) }

        let newPolicy = TLSPolicy(allowInsecureTLS: true, customCACertificateData: Data([1]))
        let newTLS = cache.record(serverID: serverID, baseURL: newEndpoint, apiKey: "second", tlsPolicy: newPolicy)
        #expect(newTLS.snapshot == nil)
    }

    @Test
    func failureRetainsLastBalanceAndThrottlesAutomaticRetries() async {
        let record = makeRecord()
        let firstCheck = Date(timeIntervalSinceReferenceDate: 100)
        await record.refresh(now: { firstCheck }) { self.snapshot(balance: 4) }

        var date = firstCheck.addingTimeInterval(301)
        await record.refresh(now: { date }) { throw URLError(.notConnectedToInternet) }
        #expect(record.snapshot?.balance == 4)
        #expect(record.lastUpdated == firstCheck)
        #expect(record.errorMessage != nil)

        var retries = 0
        let fetch = {
            retries += 1
            return self.snapshot(balance: 3)
        }
        date.addTimeInterval(29)
        await record.refresh(now: { date }, fetch: fetch)
        #expect(retries == 0)
        date.addTimeInterval(2)
        await record.refresh(now: { date }, fetch: fetch)
        #expect(retries == 1)
        #expect(record.snapshot?.balance == 3)
        #expect(record.errorMessage == nil)
    }

    @Test
    func manualAndAutomaticRefreshesShareAnInFlightRequest() async {
        let record = makeRecord()
        let response = AsyncStream<Void>.makeStream()
        let first = Task.immediate {
            await record.refresh {
                var iterator = response.stream.makeAsyncIterator()
                _ = await iterator.next()
                return self.snapshot(balance: 7)
            }
        }
        #expect(record.isRefreshing)

        let manual = Task.immediate {
            await record.refresh(force: true) {
                Issue.record("Started a second balance request while the first was in flight")
                return self.snapshot(balance: 6)
            }
        }
        response.continuation.finish()
        await first.value
        await manual.value
        #expect(record.refreshRevision == 1)
        #expect(record.snapshot?.balance == 7)
        #expect(!record.isRefreshing)
    }

    private let endpoint = "https://balance.invalid"

    private func makeRecord() -> OpenRouterBalanceRecord {
        OpenRouterBalanceCache().record(serverID: UUID(), baseURL: endpoint, apiKey: "first", tlsPolicy: .strict)
    }

    private func snapshot(balance: Double) -> OpenRouterBalanceSnapshot {
        OpenRouterBalanceSnapshot(totalUsage: 50 - balance, totalCredits: 50, balance: balance)
    }
}
