import Foundation
import Testing
@testable import FrontendAI

struct APIThinkingEffortTests {
    @Test
    func availableSettingsUseTheRequestedOrder() {
        #expect(APIThinkingEffort.allCases.map(\.displayName) == [
            "Default", "Instant", "Minimal", "Low", "Medium", "High", "Extra High", "Max"
        ])
        #expect(APIThinkingEffort.value(from: "on") == .automatic)
        #expect(APIThinkingEffort.defaultValue == .automatic)
        #expect(APIThinkingEffort.xhigh.rawValue == "xhigh")
    }

    @Test
    func openAICompatibleEffortUsesReasoningEffort() {
        let body = APIService.makeOpenAIRequestBody(
            messages: [ChatPayloadMessage(role: "user", content: "Hello")],
            config: makeConfig(type: .openai, thinkingEffort: .xhigh)
        )

        #expect(body["reasoning_effort"] as? String == "xhigh")
        #expect(body["enable_thinking"] == nil)
    }

    @Test
    func openAICompatibleNoneUsesExplicitNoneEffort() {
        let body = APIService.makeOpenAIRequestBody(
            messages: [],
            config: makeConfig(type: .openai, thinkingEffort: .none)
        )

        #expect(body["reasoning_effort"] as? String == "none")
        #expect(body["enable_thinking"] == nil)
    }

    @Test
    func automaticLeavesReasoningToTheModel() {
        let automaticBody = APIService.makeOpenAIRequestBody(
            messages: [],
            config: makeConfig(type: .openai, thinkingEffort: .automatic)
        )

        #expect(automaticBody["enable_thinking"] == nil)
        #expect(automaticBody["reasoning_effort"] == nil)
    }

    @Test
    func openRouterKeepsNestedReasoningShape() throws {
        let effortBody = APIService.makeOpenRouterRequestBody(
            messages: [],
            config: makeConfig(type: .openrouter, thinkingEffort: .max)
        )
        let automaticBody = APIService.makeOpenRouterRequestBody(
            messages: [],
            config: makeConfig(type: .openrouter, thinkingEffort: .automatic)
        )
        let effort = try #require(effortBody["reasoning"] as? [String: Any])

        #expect(effort["effort"] as? String == "max")
        #expect(effort["enabled"] == nil)
        #expect(automaticBody["reasoning"] == nil)
        #expect(automaticBody["include_reasoning"] == nil)
    }

    @Test
    func legacyOffValueMigratesToNone() {
        #expect(APIThinkingEffort.value(from: "off") == .none)
    }

    private func makeConfig(
        type: APIType,
        thinkingEffort: APIThinkingEffort
    ) -> ServerConfig {
        ServerConfig(
            type: type,
            baseURL: "https://api.example.com",
            selectedModel: "test-model",
            apiKey: nil,
            allowInsecureTLS: false,
            customCACertificateData: nil,
            thinkingEffort: thinkingEffort
        )
    }
}
