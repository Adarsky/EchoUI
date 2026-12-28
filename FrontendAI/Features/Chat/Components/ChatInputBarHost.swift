import SwiftUI

/// Gives the editor its own focus system to work around safeAreaBar's iOS 26 focus issue.
struct ChatInputBarHost: UIViewControllerRepresentable {
    let inputBar: ChatInputBar

    func makeUIViewController(context: Context) -> UIHostingController<ChatKeyboardHostContent<ChatInputBar>> {
        let controller = ChatInputController(rootView: ChatKeyboardHostContent(content: inputBar, environment: context.environment))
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

// Customize the selection menu on the composer's responder chain. SwiftUI keeps
// its own text view delegate for sizing, focus, and the draft binding.
private final class ChatInputController: UIHostingController<ChatKeyboardHostContent<ChatInputBar>> {
    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard builder.system == .context, let editor = view.activeTextEditor else { return }
        editor.addChatFormatMenu(to: builder)
    }
}

private extension UIView {
    var activeTextEditor: UITextView? {
        if isFirstResponder { return self as? UITextView }
        for child in subviews {
            if let editor = child.activeTextEditor { return editor }
        }
        return nil
    }
}
