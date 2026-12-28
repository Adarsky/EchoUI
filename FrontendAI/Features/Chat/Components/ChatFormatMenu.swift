import UIKit

private extension ChatTextFormat {
    var label: (title: String, symbol: String) {
        switch self {
        case .bold: ("Bold", "bold")
        case .italic: ("Italic", "italic")
        case .strikethrough: ("Strikethrough", "strikethrough")
        case .code: ("Code", "chevron.left.forwardslash.chevron.right")
        case .spoiler: ("Spoiler", "eye.slash")
        }
    }
}

extension UITextView {
    func addChatFormatMenu(to builder: UIMenuBuilder) {
        let selection = selectedRange
        guard builder.system == .context, isEditable, markedTextRange == nil,
              selection.length > 0, let source = text else { return }
        let actions = ChatTextFormat.allCases.compactMap { format -> UIAction? in
            guard let edit = format.edit(in: source, selection: selection) else { return nil }
            return UIAction(title: format.label.title, image: UIImage(systemName: format.label.symbol),
                            state: edit.removing ? .on : .off) { [weak self] _ in
                guard let self, isEditable, markedTextRange == nil, selectedRange == selection,
                      text == source,
                      let start = position(from: beginningOfDocument, offset: edit.range.location),
                      let end = position(from: start, offset: edit.range.length),
                      let target = textRange(from: start, to: end) else { return }
                // Use a single native edit so undo, the keyboard and the draft stay in sync.
                replace(target, withText: edit.replacement)
                selectedRange = edit.selection
            }
        }
        guard !actions.isEmpty else { return }
        builder.insertSibling(UIMenu(title: "Format", children: actions), afterMenu: .standardEdit)
    }
}
