import SwiftUI

struct StackedToasts: View {
    let glassTintOpacity: Double
    let toasts: ChatToasts

    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.scenePhase) private var scenePhase

    private var stackAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.16) : .spring(duration: 0.36, bounce: 0.14)
    }

    var body: some View {
        let items = toasts.items
        ZStack(alignment: .top) {
            if !items.isEmpty {
                ViewThatFits(in: .vertical) {
                    stack(allowsSwipe: true).fixedSize(horizontal: false, vertical: true)
                    // A swipe must scroll tall text instead of deleting the card.
                    ScrollView { stack(allowsSwipe: false) }
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .frame(maxWidth: expanded ? 358 : 430)
            }
        }
        // Keep the animation on the overlay. A new conversation can replace every
        // message at the same time as its confirmation arrives.
        .animation(stackAnimation, value: items)
        .animation(stackAnimation, value: expanded)
        .onChange(of: items) { previous, current in
            if current.count < 2 { expanded = false }
            guard let front = current.first, !previous.contains(where: { $0.id == front.id }) else { return }
            let announcement = [front.title, front.message].compactMap { $0 }.joined(separator: ". ")
            AccessibilityNotification.Announcement(announcement).post()
        }
        .sensoryFeedback(trigger: items) { previous, current in
            guard let front = current.first, !previous.contains(where: { $0.id == front.id }) else { return nil }
            return front.kind == .success ? .success : .warning
        }
        // Give the whole stack a fresh reading interval after the last event.
        // An expanded stack stays open while someone is reading it.
        .task(id: !expanded && !voiceOver && scenePhase == .active ? items : []) {
            guard !expanded, !voiceOver, scenePhase == .active,
                  items.contains(where: { $0.kind == .success }) else { return }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            guard !Task.isCancelled, items == toasts.items else { return }
            toasts.dismissConfirmations()
        }
    }

    private func stack(allowsSwipe: Bool) -> some View {
        let count = toasts.items.count
        return VStack(spacing: 8) {
            ForEach(toasts.items.prefix(expanded ? count : 1)) { item in
                let front = item.id == toasts.items.first?.id
                ChatNotificationBanner(
                    notification: item, glassTintOpacity: glassTintOpacity,
                    count: front ? count : 1, expanded: expanded, allowsSwipe: allowsSwipe,
                    toggleStack: { expanded.toggle() }, dismiss: { toasts.dismiss(item.id) }
                )
                .transition(reduceMotion ? .opacity : .offset(y: -15)
                    .combined(with: .scale(scale: 0.88, anchor: .top)).combined(with: .opacity))
                .zIndex(front ? 1 : 0)
            }
        }
    }
}
