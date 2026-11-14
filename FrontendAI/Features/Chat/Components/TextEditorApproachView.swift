import SwiftUI

struct TextEditorApproachView: View {
    
    @State private var text = ""
    
    let placeholder = "Enter Text Here"
    
    var body: some View {
        VStack {
            ScrollView {
                ZStack(alignment: .topLeading) {
                    Color.gray
                        .opacity(0.3)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    
                    Text(text.isEmpty ? placeholder : text)
                        .padding()
                        .opacity(text.isEmpty ? 1 : 0)
                    TextEditor(text: $text)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 30, alignment: .leading)
                        .cornerRadius(6.0)
                        .multilineTextAlignment(.leading)
                        .padding(9)
                }
            }
        }
    }
}

struct TextEditorApproachView_Previews: PreviewProvider {
    static var previews: some View {
        TextEditorApproachView()
    }
}

#Preview {
    TextEditorApproachView()
}
