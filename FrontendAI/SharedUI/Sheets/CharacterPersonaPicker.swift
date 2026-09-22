import SwiftUI

struct CharacterPersonaPicker: View {
    let personas: [PersonaModel]
    let currentPersona: PersonaModel?
    let globalPersona: PersonaModel?
    let hasPersonaOverride: Bool
    let onSelectPersona: (PersonaModel?) -> Void
    let onUseGlobalPersona: () -> Void

    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            HStack(spacing: 12) {
                CharacterPersonaMenuRow(
                    persona: currentPersona,
                    title: currentPersona?.name ?? "No Persona",
                    subtitle: hasPersonaOverride ? "Saved for this chat" : "Using global persona"
                )
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("character.persona-picker")
        .popover(isPresented: $isPresented) {
            ScrollView {
                VStack(spacing: 4) {
                    Text("Character Persona")
                        .font(.headline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)

                    Button {
                        onUseGlobalPersona()
                        isPresented = false
                    } label: {
                        CharacterPersonaMenuRow(
                            persona: globalPersona,
                            title: "Use Global",
                            subtitle: globalPersona?.name ?? "No Persona",
                            isSelected: !hasPersonaOverride
                        )
                        .padding(12)
                        .contentShape(.rect)
                    }
                    .accessibilityIdentifier("character.persona-global")

                    Button {
                        onSelectPersona(nil)
                        isPresented = false
                    } label: {
                        CharacterPersonaMenuRow(
                            persona: nil,
                            title: "No Persona",
                            isSelected: hasPersonaOverride && currentPersona == nil
                        )
                        .padding(12)
                        .contentShape(.rect)
                    }
                    .accessibilityIdentifier("character.persona-none")

                    if !personas.isEmpty {
                        Divider().padding(.horizontal, 12)
                        ForEach(personas) { persona in
                            Button {
                                onSelectPersona(persona)
                                isPresented = false
                            } label: {
                                CharacterPersonaMenuRow(
                                    persona: persona,
                                    title: persona.name,
                                    isSelected: hasPersonaOverride && currentPersona?.id == persona.id
                                )
                                .padding(12)
                                .contentShape(.rect)
                            }
                            .accessibilityIdentifier("character.persona.\(persona.id.uuidString)")
                        }
                    }
                }
                .padding(8)
            }
            .buttonStyle(.plain)
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: 300, height: min(440, CGFloat(personas.count + 2) * 76 + 70))
            .presentationCompactAdaptation(.popover)
        }
    }
}
