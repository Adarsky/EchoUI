import SwiftUI

/// Gives the editor its own focus system to work around safeAreaBar's iOS 26 focus issue.
struct ChatInputBarHost: UIViewControllerRepresentable {
    let inputBar: ChatInputBar

    func makeUIViewController(context: Context) -> UIHostingController<ChatKeyboardHostContent<ChatInputBar>> {
        let controller = UIHostingController(rootView: ChatKeyboardHostContent(content: inputBar, environment: context.environment))
        controller.view.backgroundColor = .clear
        controller.safeAreaRegions = []
        controller.restoresFocusAfterTransition = false
        return controller
    }

    func updateUIViewController(_ controller: UIHostingController<ChatKeyboardHostContent<ChatInputBar>>, context: Context) {
        controller.rootView = ChatKeyboardHostContent(content: inputBar, environment: context.environment)
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiViewController: UIHostingController<ChatKeyboardHostContent<ChatInputBar>>,
        context: Context
    ) -> CGSize? {
        // The dock supplies the measured draft height; keep the host bounded as it changes.
        guard let width = proposal.width, let height = proposal.height,
              width.isFinite, height.isFinite else { return nil }
        return CGSize(width: max(0, width), height: max(0, height))
    }
}
