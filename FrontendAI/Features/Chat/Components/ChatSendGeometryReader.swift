import SwiftUI

struct ChatSendGeometryReader: UIViewRepresentable {
    let onChange: (ChatSendGeometry) -> Void

    func makeUIView(context: Context) -> ChatSendGeometryView {
        let view = ChatSendGeometryView()
        view.isUserInteractionEnabled = false
        view.onChange = onChange
        return view
    }

    func updateUIView(_ view: ChatSendGeometryView, context: Context) {
        view.onChange = onChange
        view.reportGeometry()
    }

    static func dismantleUIView(_ view: ChatSendGeometryView, coordinator: ()) {
        view.onChange = nil
    }
}
