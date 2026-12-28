import Foundation
import Testing
@testable import FrontendAI

struct OpenRouterBalanceServiceTests {
    @Test
    func decodedBalancePreservesTheOneDollarBoundary() throws {
        let exact = try decode(#"{"total_credits":2.14,"total_usage":1.14}"#)
        let above = try decode(#"{"total_credits":"2.1404","total_usage":"1.14"}"#)
        let below = try decode(#"{"total_credits":2.1396,"total_usage":1.14}"#)

        let aboveBalance = try #require(above.balance)
        let belowBalance = try #require(below.balance)
        #expect(exact.balance == 1)
        #expect(aboveBalance > 1)
        #expect(belowBalance < 1)
    }

    @Test
    func booleansAreNotCreditAmounts() throws {
        let snapshot = try decode(#"{"total_credits":true,"total_usage":0}"#)
        #expect(snapshot.totalCredits == nil)
        #expect(snapshot.totalUsage == 0)
        #expect(snapshot.balance == nil)
    }

    @Test
    func creditsAloneCannotEstablishRemainingBalance() throws {
        let partial = try decode(#"{"total_credits":27}"#)
        #expect(partial.totalCredits == 27)
        #expect(partial.totalUsage == nil)
        #expect(partial.balance == nil)
    }

    private func decode(_ fields: String) throws -> OpenRouterBalanceSnapshot {
        try OpenRouterBalanceService.decodeSnapshot(from: Data("{\"data\":\(fields)}".utf8))
    }
}
