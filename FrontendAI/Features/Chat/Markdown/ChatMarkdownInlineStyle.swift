import SwiftUI

enum ChatMarkdownInlineStyle {
    static func applyingEmphasisColor(to text: AttributedString, textColor: Color) -> AttributedString {
        var result = text
        for run in text.runs where run.inlinePresentationIntent?.contains(.emphasized) == true {
            result[run.range].foregroundColor = textColor.opacity(0.72)
        }
        return result
    }
}
