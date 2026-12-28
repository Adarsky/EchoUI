import SwiftUI
import UIKit

/// A fixed viewport whose text, selection, undo history, and scrolling are owned by UIKit.
struct ScrollingTextEditor: UIViewRepresentable {
    @Binding var text: String
    let title: String
    var allowsChatFormatting = false

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeUIView(context: Context) -> EditorTextView {
        let textView = EditorTextView(usingTextLayoutManager: true)
        textView.font = .preferredFont(forTextStyle: .body)
        textView.adjustsFontForContentSizeCategory = true
        textView.backgroundColor = .systemBackground
        textView.textColor = .label
        textView.textContainer.lineFragmentPadding = 0
        textView.textContainerInset = UIEdgeInsets(top: 16, left: 20, bottom: 80, right: 20)
        textView.keyboardDismissMode = .interactive
        textView.alwaysBounceVertical = true
        textView.contentInsetAdjustmentBehavior = .never
        textView.accessibilityLabel = title
        textView.accessibilityIdentifier = "expanded-editor.text"
        textView.text = text
        textView.delegate = context.coordinator
        return textView
    }

    func updateUIView(_ textView: EditorTextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.text = $text
        textView.allowsChatFormatting = allowsChatFormatting
        textView.accessibilityLabel = title

        // A binding echo must never replace the document: doing so resets native
        // selection/composition and makes the scroll position jump near the end.
        guard text != coordinator.lastSynchronizedText,
              textView.markedTextRange == nil else { return }
        coordinator.lastSynchronizedText = text
        let selection = textView.selectedRange
        textView.text = text
        let length = (text as NSString).length
        let location = min(selection.location, length)
        textView.selectedRange = NSRange(location: location, length: min(selection.length, length - location))
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var text: Binding<String>
        var lastSynchronizedText: String

        init(text: Binding<String>) {
            self.text = text
            lastSynchronizedText = text.wrappedValue
        }

        func textViewDidChange(_ textView: UITextView) {
            let updatedText = textView.text ?? ""
            lastSynchronizedText = updatedText
            text.wrappedValue = updatedText
        }
    }
}
