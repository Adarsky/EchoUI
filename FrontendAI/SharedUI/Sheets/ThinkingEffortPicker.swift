import SwiftUI

struct ThinkingEffortPicker: View {
    let selection: APIThinkingEffort

    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 10) {
                Image(systemName: "brain.head.profile")
                    .foregroundStyle(.secondary)
                    .frame(width: 22)

                Text("Thinking Effort")
                    .foregroundStyle(.secondary)

                Spacer(minLength: 10)

                Text(selection == .none ? "Instant" : selection.displayName)
                    .foregroundStyle(.primary)

                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline)
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("character.thinking-effort-picker")
    }
}
