import Foundation

struct ChatMathExpression: Hashable, Sendable {
    let source: String
    let isDisplay: Bool
}

enum ChatMathAttribute: AttributedStringKey {
    typealias Value = ChatMathExpression
    static let name = "ChatMarkdown.Math"
}

struct ChatMarkdownInline: Identifiable, Equatable {
    let id: Int
    var text: AttributedString
    var imageURL: URL?
    var spoilerID: Int?
    var displayMath: ChatMathExpression?
}
