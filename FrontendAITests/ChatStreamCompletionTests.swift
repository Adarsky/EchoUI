import Testing
@testable import FrontendAI

struct ChatStreamCompletionTests {
    @Test
    func openAICompletionReasonEndsStreamWithoutDoneSentinel() throws {
        let event = """
        {
          "choices": [
            {
              "delta": { "role": "assistant", "content": "Finished reply" },
              "index": 0,
              "finish_reason": "stop"
            }
          ]
        }
        """
        var resultParts: [String] = []
        var streamedParts: [String] = []

        let didFinish = try APIService.appendOpenAIEvent(
            event,
            to: &resultParts,
            onStream: { streamedParts.append($0) }
        )

        #expect(didFinish)
        #expect(resultParts == ["Finished reply"])
        #expect(streamedParts == ["Finished reply"])
    }

    @Test
    func openRouterCompletionReasonEndsStreamAndClosesThinking() throws {
        let event = """
        {
          "choices": [
            {
              "delta": {},
              "index": 0,
              "finish_reason": "stop"
            }
          ]
        }
        """
        var resultParts = ["<think>", "Reasoning"]
        var streamedParts: [String] = []
        var thinkingOpened = true
        var thinkingClosed = false

        let didFinish = try APIService.appendOpenRouterEvent(
            event,
            to: &resultParts,
            thinkingOpened: &thinkingOpened,
            thinkingClosed: &thinkingClosed,
            onStream: { streamedParts.append($0) }
        )

        #expect(didFinish)
        #expect(thinkingClosed)
        #expect(resultParts == ["<think>", "Reasoning", "</think>"])
        #expect(streamedParts == ["</think>"])
    }
}

extension ChatStreamCompletionTests {
    @Test(arguments: [" ", "visible"])
    func contentWithoutLeadingReasoningAlsoEndsThinkingPhase(_ content: String) throws {
        let events = [
            #"{"choices":[{"delta":{"content":"\#(content)"}}]}"#,
            #"{"choices":[{"delta":{"reasoning":"late"}}]}"#,
            #"{"choices":[{"delta":{"content":"tail"}}]}"#
        ]
        var parts = [String]()
        var opened = false
        var closed = false
        for event in events {
            _ = try APIService.appendOpenRouterEvent(event, to: &parts, thinkingOpened: &opened,
                                                     thinkingClosed: &closed, onStream: nil)
        }
        #expect(parts == [content, "tail"])
    }

    @Test
    func nullReasoningFallsBackToDetailsAndDoneClosesBlock() throws {
        let events = [
            #"{"choices":[{"delta":{"reasoning":null,"reasoning_details":[{"text":"a"},{"text":"a"}]}}]}"#,
            #"{"choices":[{"delta":{"reasoning":"b","reasoning_details":[{"text":"b"}]}}]}"#,
            "[DONE]"
        ]
        var parts = [String]()
        var opened = false
        var closed = false
        for event in events {
            _ = try APIService.appendOpenRouterEvent(event, to: &parts, thinkingOpened: &opened,
                                                     thinkingClosed: &closed, onStream: nil)
        }
        #expect(parts.joined() == "<think>aab</think>")
        #expect(closed)
    }

    @Test
    func singleOpenAIChoiceCanOmitItsIndex() throws {
        var parts = [String]()
        let event = #"{"choices":[{"delta":{"content":"answer"},"finish_reason":"stop"}]}"#
        let finished = try APIService.appendOpenAIEvent(event, to: &parts, onStream: nil)
        #expect(finished)
        #expect(parts == ["answer"])
    }
}
