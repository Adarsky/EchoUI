import Foundation
import Testing
@testable import FrontendAI

struct OpenRouterBalanceReelsTests {
    @Test
    func unchangedDigitsRollThenStopAtTheOriginalAmount() throws {
        let reels = OpenRouterBalanceReels(amount: "$3.91", original: "$3.91", responseDelay: 0)
        let duration = try #require(reels.duration)
        #expect(duration > 0.13 && duration < 1)
        #expect(reels.columns.map(\.initialDigit) == [3, 9, 1])
        for column in reels.columns {
            #expect(column.position(at: 0.1) > Double(column.initialDigit) + 3)
            #expect(Int(column.position(at: duration)) % 10 == column.targetDigit)
            #expect(column.position(at: duration + 2) == column.position(at: duration))
        }
    }

    @Test
    func aSlowResponseSettlesFromTheCurrentRotation() throws {
        let amount = "−10,00 $"
        let waiting = OpenRouterBalanceReels(amount: amount, original: "9,99 $", responseDelay: nil)
        let response = OpenRouterBalanceReels(amount: amount, original: "9,99 $", responseDelay: 5)
        #expect(waiting.duration == nil)
        let duration = try #require(response.duration)
        #expect(duration > 5 && duration < 6)
        #expect(response.columns.map(\.initialDigit) == [0, 9, 9, 9])
        for (running, stopping) in zip(waiting.columns, response.columns) {
            #expect(running.position(at: 5) == stopping.position(at: 5))
            #expect(Int(stopping.position(at: duration)) % 10 == stopping.targetDigit)
        }
    }

    @Test
    func arabicIndicReelsKeepTheOriginalCurrencyContextAndDigitAlphabet() {
        let amount = "\u{061C}-\u{200F}١٬٢٣٤٫٥٦ US$"
        let reels = OpenRouterBalanceReels(amount: amount, original: amount, responseDelay: 0)
        #expect(String(reels.stationary.characters) == amount)
        #expect(reels.columns.map(\.targetDigit) == [1, 2, 3, 4, 5, 6])
        #expect(String(reels.columns[0].glyphs[7].characters) == "\u{061C}-\u{200F}٧٬٢٣٤٫٥٦ US$")
        #expect(String(reels.columns[5].glyphs[9].characters) == "\u{061C}-\u{200F}١٬٢٣٤٫٥٩ US$")
    }
}
