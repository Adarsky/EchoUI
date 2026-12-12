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
    func chatNotifications(_ notification: Binding<ChatNotification?>) -> some View {
        environment(\.chatClipboard, ChatClipboard { notification.wrappedValue = .copied })
            .overlay(alignment: .top) {
                ChatNotificationOverlay(notification: notification)
            }
    }
}
