import UIKit

final class EditorTextView: UITextView {
    private var hasFocusedInitially = false
    var allowsChatFormatting = false

    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        if allowsChatFormatting { addChatFormatMenu(to: builder) }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, !hasFocusedInitially else { return }
        hasFocusedInitially = true
        becomeFirstResponder()
    }
}
