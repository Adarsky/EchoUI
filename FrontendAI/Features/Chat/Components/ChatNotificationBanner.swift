import SwiftUI

struct ChatNotificationBanner: View {
    let notification: ChatNotification
    let glassTintOpacity: Double
    let count: Int
    let expanded: Bool
    let allowsSwipe: Bool
    let toggleStack: () -> Void
    let dismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.chatAppearance) private var appearance
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 32
    @GestureState private var offset: CGFloat = 0

    private var accent: Color { notification.kind == .success ? .green : .orange }
    private var hasCloseButton: Bool { expanded || !allowsSwipe || voiceOver || notification.kind == .error }
    private var depth: Int { expanded ? 0 : min(2, count - 1) }
    private var shape: RoundedRectangle { .init(cornerRadius: 26, style: .continuous) }

    private var content: some View {
        HStack(spacing: 0) {
            Image(systemName: notification.symbolName)
                .font(.subheadline.weight(.semibold))
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(accent)
                .frame(width: min(44, iconSize), height: min(44, iconSize))
                .background(accent.opacity(0.13), in: Circle())
                .accessibilityHidden(true)
                .padding(.trailing, 10)

            VStack(alignment: .leading, spacing: 3) {
                Text(notification.title)
                    .font(.subheadline.weight(.semibold))
                if let message = notification.message {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: expanded ? .infinity : nil, alignment: .leading)
            .padding(.vertical, notification.message == nil ? 6 : 10)
            .accessibilityElement(children: .combine)

            if count > 1 {
                Button(action: toggleStack) {
                    HStack(spacing: 3) {
                        Text(count.formatted()).monospacedDigit()
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    }
                    .font(.footnote.weight(.semibold))
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
                }
                .padding(.leading, 5)
                .accessibilityLabel(expanded ? "Collapse notifications" : "Show notifications")
                .accessibilityValue(count.formatted())
                .accessibilityIdentifier("chat.toasts.toggle")
            }
            if hasCloseButton {
                Button(action: dismiss) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.semibold))
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .accessibilityLabel("Dismiss notification")
                .accessibilityIdentifier("chat.toasts.dismiss")
            }
        }
        .buttonStyle(.plain)
        .padding(.leading, 9)
        .padding(.trailing, count > 1 || hasCloseButton ? 4 : 18)
        .padding(.vertical, 3)
        .frame(minHeight: 50)
    }

    private var stackLayers: some View {
        ForEach((0..<depth).reversed(), id: \.self) { layer in
            let distance = CGFloat(layer + 1)
            shape.fill(Color(.secondarySystemGroupedBackground))
                .overlay { shape.strokeBorder(.primary.opacity(0.1), lineWidth: 0.8) }
                .padding(.horizontal, 8 * distance)
                .offset(y: 7 * distance)
                .opacity(1 - Double(distance) * 0.18)
        }
    }

    var body: some View {
        content
            .background { surface }
            .background { stackLayers }
            .shadow(color: .black.opacity(0.13), radius: 11, y: 5)
            .contentShape(shape)
            .onTapGesture {
                if count > 1 { toggleStack() }
                else if notification.kind == .success { dismiss() }
            }
            .offset(y: reduceMotion ? 0 : offset)
            .opacity(max(0.35, 1 + Double(offset) / 100))
            .simultaneousGesture(swipeToDismiss, isEnabled: allowsSwipe)
            .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: offset == 0)
            .padding(.bottom, CGFloat(depth) * 7)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("chat-notification")
            .accessibilityAction(.escape, dismiss)
    }

    @ViewBuilder private var surface: some View {
        if reduceTransparency {
            shape.fill(Color(.secondarySystemGroupedBackground))
        } else if appearance.notificationMaterial == .glass {
            Color.clear.glassEffect(.regular.tint(accent.opacity(glassTintOpacity)), in: shape)
        } else {
            shape.fill(.ultraThinMaterial)
                .overlay { shape.fill(accent.opacity(glassTintOpacity)) }
        }
    }

    private var swipeToDismiss: some Gesture {
        DragGesture(minimumDistance: 8)
            .updating($offset) { drag, value, _ in value = min(0, drag.translation.height) }
            .onEnded { drag in
                if drag.translation.height < -22 || drag.predictedEndTranslation.height < -58 {
                    dismiss()
                }
            }
    }
}

#Preview("Chat confirmations") {
    let toasts = ChatToasts()
    toasts.show(.branched)
    toasts.show(.newChat)
    return StackedToasts(glassTintOpacity: 0.08, toasts: toasts)
}
