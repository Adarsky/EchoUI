import Testing
@testable import FrontendAI

struct ChatSystemPromptTests {
    @Test
    func legacyLineBreaksLeavePathsAndLinksAlone() {
        let paths = "/news /new/notes https://example.invalid/nThird"
        #expect(CharacterTextFormatting.normalized("First/nSecond/n/nThird \(paths)") == "First\nSecond\n\nThird \(paths)")
    }

    @Test @MainActor
    func payloadKeepsTheEditedGreetingAndRespectsDeletionAndRegeneration() {
        let greeting = ChatMessageModel(content: "Hello", isUser: false, isGreeting: true)
        greeting.replaceCurrentVariant(with: "Welcome")
        let question = ChatMessageModel(content: "Question", isUser: true)
        let reply = ChatMessageModel(content: "Hello", isUser: false)
        let history = [greeting, question, reply]
        let payload = ChatConversationContext.payload(messages: history, systemPrompt: "Role", upTo: 2)
        #expect(payload.map(\.role) == ["system", "user", "assistant", "user"])
        #expect(payload.map(\.content) == ["Role", ".", "Welcome", "Question"])
        let withoutGreeting = ChatConversationContext.payload(messages: [question, reply], systemPrompt: "")
        #expect(withoutGreeting.map(\.content) == ["Question", "Hello"])
    }

    @Test @MainActor
    func longContextIncludesTheGreetingOnceAndSkipsFailedReplies() {
        let greeting = ChatMessageModel(content: "Welcome", isUser: false, isGreeting: true)
        let questions = (0..<300).map { ChatMessageModel(content: String($0), isUser: true) }
        let failed = ChatMessageModel(content: "Partial", isUser: false)
        failed.setFailure(.init(kind: .offline, message: "Offline"))
        let payload = ChatConversationContext.payload(messages: [greeting] + questions + [failed], systemPrompt: "")
        #expect(payload.map(\.content) == [".", "Welcome"] + (1..<300).map(String.init))
    }

    @Test func disabledPreservesPersonaAndCharacterPrompts() {
        let prompt = ChatSystemPrompt.make(
            persona: "First\\nline", character: "Character", includeMarkdownInstructions: false
        )
        #expect(prompt == "First\nline\n\nCharacter")
        let empty = ChatSystemPrompt.make(persona: nil, character: "", includeMarkdownInstructions: false)
        #expect(empty.isEmpty)
    }

    @Test func enabledAppendsTheSameInstructionsWithOrWithoutExistingPrompts() {
        let instructions = ChatSystemPrompt.make(persona: nil, character: "", includeMarkdownInstructions: true)
        #expect(instructions.contains("*actions*"))
        #expect(instructions.contains("**key details**"))
        #expect(instructions.contains("<spoiler>hidden text</spoiler>"))

        let prompt = ChatSystemPrompt.make(persona: "Persona", character: "Character", includeMarkdownInstructions: true)
        #expect(prompt == "Persona\n\nCharacter\n\n" + instructions)
    }
}
