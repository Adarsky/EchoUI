import SwiftUI

struct ThinkingEffortPicker: View {
    let selection: APIThinkingEffort
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            CharacterAPIRow(
                icon: Image(systemName: "brain.head.profile"),
                title: Text("Thinking Effort"),
                detail: selection.displayName
            ) {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("character.thinking-effort-picker")
    }
}
