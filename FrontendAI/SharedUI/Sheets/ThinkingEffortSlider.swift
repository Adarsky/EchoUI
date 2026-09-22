import SwiftUI

struct ThinkingEffortSlider: View {
    @Binding var selection: APIThinkingEffort

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var dragProgress: CGFloat?

    private let efforts = APIThinkingEffort.allCases
    private let inset: CGFloat = 10
    private let trackHeight: CGFloat = 44

    private var selectedIndex: Int { efforts.firstIndex(of: selection) ?? 0 }
    private var progress: CGFloat {
        dragProgress ?? CGFloat(selectedIndex) / CGFloat(efforts.count - 1)
    }
    private var previewIndex: Int { Int((progress * CGFloat(efforts.count - 1)).rounded()) }
    private var selectionName: String {
        let effort = efforts[previewIndex]
        return effort == .none ? "Instant" : effort.displayName
    }

    var body: some View {
        VStack(spacing: 12) {
            Text(selectionName)
                .font(.title3.weight(.semibold))
                .accessibilityHidden(true)

            GeometryReader { geometry in
                let travel = max(0, geometry.size.width - 2 * inset - trackHeight)
                let position = travel * progress
                let isRTL = layoutDirection == .rightToLeft

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.clear)
                        .glassEffect(.regular, in: .capsule)

                    Capsule()
                        .fill(Color.blue.gradient)
                        .frame(width: trackHeight + position, height: trackHeight)
                        .offset(x: isRTL ? inset + travel - position : inset)

                    ForEach(efforts.indices, id: \.self) { index in
                        Circle()
                            .fill(index <= previewIndex ? Color.white.opacity(0.3) : Color.secondary.opacity(0.5))
                            .frame(width: 8, height: 8)
                            .offset(x: inset + trackHeight / 2 - 4 + travel * CGFloat(isRTL ? efforts.count - 1 - index : index) / CGFloat(efforts.count - 1))
                    }

                    Circle()
                        .fill(.white)
                        .frame(width: 36, height: 36)
                        .shadow(color: .black.opacity(0.12), radius: 3, y: 2)
                        .offset(x: inset + 4 + (isRTL ? travel - position : position))
                }
                .frame(height: 64)
                // Offsets use physical coordinates so the fill and thumb agree in RTL.
                .environment(\.layoutDirection, .leftToRight)
                .contentShape(.capsule)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .updating($dragProgress) { value, state, transaction in
                            guard isEnabled else { return }
                            // A tap keeps the old position until release so the dot can spring into place.
                            guard isDrag(value) else { return }
                            // Follow the finger without springs, model writes, or parent invalidations.
                            transaction.animation = nil
                            state = normalizedProgress(at: value.location.x, travel: travel)
                        }
                        .onEnded { value in
                            let progress = normalizedProgress(at: value.location.x, travel: travel)
                            select(
                                index: Int((progress * CGFloat(efforts.count - 1)).rounded()),
                                animated: !isDrag(value)
                            )
                        }
                )
            }
            .frame(height: 64)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Thinking effort")
            .accessibilityValue(selectionName)
            .accessibilityIdentifier("character.thinking-effort")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: select(index: selectedIndex + 1, animated: true)
                case .decrement: select(index: selectedIndex - 1, animated: true)
                @unknown default: break
                }
            }

            HStack {
                Text("Instant")
                Spacer()
                Text("Max")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
        .padding(.vertical, 8)
        .opacity(isEnabled ? 1 : 0.5)
        .sensoryFeedback(.selection, trigger: previewIndex)
    }

    private func normalizedProgress(at x: CGFloat, travel: CGFloat) -> CGFloat {
        guard travel > 0 else { return 0 }
        let fraction = min(1, max(0, (x - inset - trackHeight / 2) / travel))
        return layoutDirection == .rightToLeft ? 1 - fraction : fraction
    }

    private func isDrag(_ value: DragGesture.Value) -> Bool {
        hypot(value.translation.width, value.translation.height) >= 8
    }

    private func select(index: Int, animated: Bool) {
        guard isEnabled else { return }
        let effort = efforts[min(efforts.count - 1, max(0, index))]
        guard effort != selection else { return }
        if animated && !reduceMotion {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                selection = effort
            }
        } else {
            selection = effort
        }
    }
}
