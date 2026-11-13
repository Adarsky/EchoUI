import SwiftUI

struct ChatScreenView: View {
    let model: ChatScreenModel
    let bindings: ChatScreenBindings
    let actions: ChatScreenActions

    var body: some View {
        ChatKeyboardHost(content: ChatScreenContent(model: model, bindings: bindings, actions: actions))
            .ignoresSafeArea(.keyboard, edges: .bottom)
    }
}
