import SwiftUI

struct CreatePersonaView: View {
    var onCreate: ((PersonaModel) -> Void)?

    var body: some View {
        PersonaEditorView(onCreate: onCreate)
    }
}
