import SwiftUI

/// Own keyboard avoidance in one place. SwiftUI can lose its keyboard safe area
/// when NavigationStack restores focus after a pop on iOS 26.
struct ChatKeyboardHost<Content: View>: UIViewControllerRepresentable {
    let content: Content

    func makeUIViewController(context: Context) -> ChatKeyboardViewController<Content> {
        ChatKeyboardViewController(content: content, environment: context.environment)
    }

    func updateUIViewController(_ controller: ChatKeyboardViewController<Content>, context: Context) {
        controller.host.rootView = ChatKeyboardHostContent(content: content, environment: context.environment)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiViewController: ChatKeyboardViewController<Content>, context: Context) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height,
              width.isFinite, height.isFinite else { return nil }
        return CGSize(width: max(0, width), height: max(0, height))
    }
}
