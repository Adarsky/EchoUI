import Testing
@testable import FrontendAI

struct ChatSystemPromptTests {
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
