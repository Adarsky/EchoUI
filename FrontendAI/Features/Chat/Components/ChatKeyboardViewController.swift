import SwiftUI

final class ChatKeyboardViewController<Content: View>: UIViewController {
    let host: UIHostingController<ChatKeyboardHostContent<Content>>

    init(content: Content, environment: EnvironmentValues) {
        host = UIHostingController(rootView: ChatKeyboardHostContent(content: content, environment: environment))
        super.init(nibName: nil, bundle: nil)
        restoresFocusAfterTransition = false
        host.restoresFocusAfterTransition = false
        // The keyboard guide below owns the viewport; don't apply keyboard insets twice.
        host.safeAreaRegions = []
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor)
        ])
        host.didMove(toParent: self)
    }

    override func viewWillDisappear(_ animated: Bool) {
        view.endEditing(true)
        super.viewWillDisappear(animated)
    }
}
