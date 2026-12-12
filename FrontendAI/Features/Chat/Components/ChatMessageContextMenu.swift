import SwiftUI
import UIKit

/// SwiftUI Menu has no destructive role for the label of a submenu.
struct ChatMessageContextMenu<Content: View>: View {
    let menu: () -> UIMenu?
    @ViewBuilder let content: Content

    var body: some View {
        ChatMessageMenuHost(menu: menu) {
            // A streaming reply can grow before the chat row updates the host's bounds.
            content
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
        }
    }
}

private struct ChatMessageMenuHost<Content: View>: UIViewControllerRepresentable {
    let menu: () -> UIMenu?
    @ViewBuilder let content: Content

    func makeCoordinator() -> Coordinator {
        Coordinator(menu: menu)
    }

    func makeUIViewController(context: Context) -> UIHostingController<ChatKeyboardHostContent<Content>> {
        let controller = UIHostingController(
            rootView: ChatKeyboardHostContent(content: content, environment: context.environment)
        )
        controller.safeAreaRegions = []
        controller.sizingOptions = .intrinsicContentSize
        controller.view.backgroundColor = .clear
        controller.view.addInteraction(UIContextMenuInteraction(delegate: context.coordinator))
        return controller
    }

    func updateUIViewController(_ controller: UIHostingController<ChatKeyboardHostContent<Content>>, context: Context) {
        context.coordinator.menu = menu
        controller.rootView = ChatKeyboardHostContent(content: content, environment: context.environment)
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiViewController: UIHostingController<ChatKeyboardHostContent<Content>>,
        context: Context
    ) -> CGSize? {
        // Measure the full message at its wrapping width, even while the host is shorter.
        uiViewController.sizeThatFits(in: CGSize(
            width: proposal.width ?? .greatestFiniteMagnitude, height: .greatestFiniteMagnitude
        ))
    }

    final class Coordinator: NSObject, UIContextMenuInteractionDelegate {
        var menu: () -> UIMenu?

        init(menu: @escaping () -> UIMenu?) {
            self.menu = menu
        }

        func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction,
            configurationForMenuAtLocation location: CGPoint
        ) -> UIContextMenuConfiguration? {
            guard let menu = menu() else { return nil }
            return UIContextMenuConfiguration(actionProvider: { _ in menu })
        }
    }
}
