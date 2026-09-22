import SwiftUI

struct ChatResponseControls: View {
    let currentIndex: Int
    let variantCount: Int
    let showsRegenerate: Bool
    let isDisabled: Bool
    let regenerateRotation: Double
    let previous: () -> Void
    let next: () -> Void
    let regenerate: () -> Void

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 0) {
                ChatMessageActionButton(title: "Previous response", symbol: "chevron.left", action: previous)
                    .disabled(variantCount < 2)
                ChatMessageActionButton(title: "Next response", symbol: "chevron.right", action: next)
                    .disabled(variantCount < 2)
                if showsRegenerate {
                    ChatMessageActionButton(title: "Regenerate response", symbol: "arrow.clockwise",
                                            rotation: regenerateRotation, action: regenerate)
                }
                Text("\(currentIndex + 1)/\(max(variantCount, 1))")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 44)
            }
            .disabled(isDisabled)
        }
        .accessibilityIdentifier("chat.response-controls")
    }
}
