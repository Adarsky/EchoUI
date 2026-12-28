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

    @ScaledMetric(relativeTo: .body) private var buttonDiameter: CGFloat = ChatResponseControls.defaultButtonDiameter
    private static let defaultButtonDiameter: CGFloat = 32

    /// Reserve exactly the space the actions will occupy without rendering their glass or hit targets.
    struct ReservedSpace: View {
        @ScaledMetric(relativeTo: .body) private var diameter: CGFloat = ChatResponseControls.defaultButtonDiameter

        var body: some View {
            Color.clear
                .frame(height: max(ChatMessageActionButton.minimumHitDiameter, diameter))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    var body: some View {
        let hitInset = max(0, (ChatMessageActionButton.minimumHitDiameter - buttonDiameter) / 2)
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 0) {
                ChatMessageActionButton(title: "Previous response", symbol: "chevron.left", diameter: buttonDiameter, action: previous)
                    .disabled(variantCount < 2)
                ChatMessageActionButton(title: "Next response", symbol: "chevron.right", diameter: buttonDiameter, action: next)
                    .disabled(variantCount < 2)
                if showsRegenerate {
                    ChatMessageActionButton(title: "Regenerate response", symbol: "arrow.clockwise",
                                            diameter: buttonDiameter, rotation: regenerateRotation, action: regenerate)
                }
                Text("\(currentIndex + 1)/\(max(variantCount, 1))")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 44)
            }
            .disabled(isDisabled)
        }
        // Align the visible circle while keeping its larger hit target centered.
        .padding(.leading, -hitInset)
        .accessibilityIdentifier("chat.response-controls")
    }
}
