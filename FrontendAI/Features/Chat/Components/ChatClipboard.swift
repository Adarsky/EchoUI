import SwiftUI
import UIKit

struct ChatClipboard {
    var didCopy: @MainActor () -> Void = {}

    @MainActor
    func copy(_ text: String) {
        UIPasteboard.general.string = text
        didCopy()
    }
}

extension EnvironmentValues {
    @Entry var chatClipboard = ChatClipboard()
}

extension View {
    func chatNotifications(_ toasts: ChatToasts, obscured: Bool = false) -> some View {
        environment(\.chatClipboard, ChatClipboard { toasts.show(.copied) })
            .overlay(alignment: .top) {
                StackedToasts(glassTintOpacity: 0.08, toasts: toasts)
                    // The attachment menu can reach the top in landscape.
                    .opacity(obscured ? 0 : 1)
                    .allowsHitTesting(!obscured)
                    .accessibilityHidden(obscured)
            }
    }
}
