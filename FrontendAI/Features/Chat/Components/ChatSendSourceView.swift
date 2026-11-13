import SwiftUI

struct ChatSendSourceView: View {
    let source: ChatSendSource

    var body: some View {
        Text(verbatim: source.text)
            .font(.body)
            .foregroundStyle(.primary)
            .lineLimit(5)
            .frame(width: max(1, source.geometry.frame.width - source.textLeadingInset - source.textTrailingInset),
                   height: max(1, source.geometry.frame.height - source.textVerticalInset * 2), alignment: .topLeading)
            .clipped()
            .offset(x: source.textLeadingInset, y: source.textVerticalInset)
    }
}
