import SwiftUI

struct ChatDeleteConfirmationButton: View {
    let messageCount: Int
    let action: () -> Void

    var body: some View {
        Button(role: .destructive, action: action) {
            if messageCount == 1 {
                Text("Delete from This Chat")
            } else {
                Text("Delete \(messageCount) Messages from This Chat")
            }
        }
        .accessibilityIdentifier("chat.delete.confirm")
    }
}
