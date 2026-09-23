import SwiftUI

struct CharacterTextEditorSection: View {
    let title: String
    let placeholder: String
    let footer: String
    @Binding var text: String
    var focusedField: FocusState<CharacterEditorField?>.Binding
    let field: CharacterEditorField
    var prefersExpandedEditor = false

    @State private var isExpanded = false
    @State private var expandedText = ""

    var body: some View {
        Section {
            VStack(alignment: .leading) {
                HStack {
                    Text("About \(TokenUsageEstimator.estimatedTokenCount(for: text).formatted()) tokens")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    Spacer()

                    Button(action: expand) {
                        Label("Expand \(title)", systemImage: "arrow.up.left.and.arrow.down.right")
                            .labelStyle(.iconOnly)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.borderless)
                }
                Divider()
                if prefersExpandedEditor {
                    Button(action: expand) {
                        Text(text.isEmpty ? placeholder : String(text.prefix(280)))
                            .lineLimit(4)
                            .foregroundStyle(text.isEmpty ? .secondary : .primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Edit \(title)")
                } else {
                    TextField(placeholder, text: $text, axis: .vertical)
                        .lineLimit(4...7)
                        .focused(focusedField, equals: field)
                        .accessibilityLabel(title)
                }
            }
            .sheet(isPresented: $isExpanded, onDismiss: finishEditing) {
                ExpandedTextEditorSheet(text: $expandedText, title: title, placeholder: placeholder)
            }
        } header: {
            Text(title)
        } footer: {
            Text(footer)
        }
    }

    private func expand() {
        focusedField.wrappedValue = nil
        expandedText = text
        isExpanded = true
    }

    private func finishEditing() {
        if text != expandedText {
            text = expandedText
        }
    }
}
