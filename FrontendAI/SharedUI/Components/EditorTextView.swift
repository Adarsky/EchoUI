import UIKit

final class EditorTextView: UITextView {
    private var hasFocusedInitially = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, !hasFocusedInitially else { return }
        hasFocusedInitially = true
        becomeFirstResponder()
    }
}
