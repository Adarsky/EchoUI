import SwiftUI

struct ThinkingEffortSlider: View {
    @Binding var selection: APIThinkingEffort
    let efforts: [APIThinkingEffort]

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var dragProgress: CGFloat?
    @State private var feedback = ThinkingEffortFeedback()

    private let inset: CGFloat = 10
    private let trackHeight: CGFloat = 44

    private var intervals: CGFloat { CGFloat(max(1, efforts.count - 1)) }
    private var selectedIndex: Int { efforts.firstIndex(of: selection) ?? 0 }
    private var progress: CGFloat { dragProgress ?? CGFloat(selectedIndex) / intervals }
    private var previewIndex: Int { index(at: progress) }

    var body: some View {
        if efforts.count > 1, let first = efforts.first, let last = efforts.last {
            VStack(spacing: 8) {
                ThinkingEffortReel(efforts: efforts, position: CGFloat(previewIndex))
                    .font(.title3.weight(.semibold))
                    .animation(reelAnimation, value: previewIndex)

                track

                HStack {
                    Text(first.displayName)
                    Spacer()
                    Text(last.displayName)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            }
            .padding(.vertical, 8)
            .opacity(isEnabled ? 1 : 0.5)
            .onChange(of: dragProgress.map(index(at:)), previewDrag)
            .thinkingEffortFeedback(feedback)
        } else {
            let value = efforts.first?.displayName ?? "Unavailable"
            Text(value)
                .font(.title3)
                .accessibilityLabel("Thinking effort")
                .accessibilityValue(value)
                .accessibilityIdentifier("character.thinking-effort")
        }
    }

    private var reelAnimation: Animation? {
        guard !reduceMotion else { return nil }
        return dragProgress == nil ? .spring(duration: 0.36, bounce: 0.12) : .spring(duration: 0.22, bounce: 0.05)
    }

    private var track: some View {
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
                    let step = isRTL ? efforts.count - 1 - index : index
                    Circle()
                        .fill(index <= previewIndex ? Color.white.opacity(0.3) : Color.secondary.opacity(0.5))
                        .frame(width: 8, height: 8)
                        .offset(x: inset + trackHeight / 2 - 4 + travel * CGFloat(step) / intervals)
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
                        guard state != nil || isDrag(value) else { return }
                        // Follow the finger without springs, model writes, or parent invalidations.
                        transaction.animation = nil
                        state = normalizedProgress(at: value.location.x, travel: travel)
                    }
                    .onEnded { value in
                        let progress = normalizedProgress(at: value.location.x, travel: travel)
                        select(
                            index: index(at: progress),
                            animated: dragProgress == nil && !isDrag(value)
                        )
                    }
            )
        }
        .frame(height: 64)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Thinking effort")
        .accessibilityValue(efforts[previewIndex].displayName)
        .accessibilityIdentifier("character.thinking-effort")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: select(index: selectedIndex + 1, animated: true)
            case .decrement: select(index: selectedIndex - 1, animated: true)
            @unknown default: break
            }
        }
    }

    private func index(at fraction: CGFloat) -> Int {
        Int((fraction * intervals).rounded())
    }

    private func previewDrag(from previous: Int?, to next: Int?) {
        guard isEnabled, let next, next != (previous ?? selectedIndex), efforts.indices.contains(next) else { return }
        feedback.play(efforts[next])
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
        guard isEnabled, efforts.indices.contains(index) else { return }
        let effort = efforts[index]
        if index != previewIndex { feedback.play(effort) }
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
