import SwiftUI

struct EditPersonaView: View {
    let persona: PersonaModel

    var body: some View {
        PersonaEditorView(source: persona)
    }
}
