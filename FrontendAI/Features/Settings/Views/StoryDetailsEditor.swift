import SwiftUI
import SwiftData

struct StoryDetailsEditor: View {
    let history: ChatHistory
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(PrivateChatAccess.self) private var access: PrivateChatAccess?
    @Query private var folders: [ChatFolder]
    @State private var title: String
    @State private var cover: Data?
    @State private var loading = false
    @State private var failed = false

    init(history: ChatHistory) {
        self.history = history
        _title = State(initialValue: history.storyTitle ?? "")
        _cover = State(initialValue: history.storyCover)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Story title", text: $title)
                        .accessibilityIdentifier("story.title")
                        .onChange(of: title) { _, value in title = String(value.prefix(100)) }
                } footer: { Text("Leave blank to use the first message.") }
                Section {
                    StoryCoverPicker(data: $cover, loading: $loading)
                }
                if let cover, let image = UIImage(data: cover) {
                    Color.clear.frame(height: 154)
                        .overlay { Image(uiImage: image).resizable().scaledToFill() }
                        .clipped().listRowInsets(EdgeInsets())
                }
            }
            .navigationTitle("Edit Story")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(loading)
                }
            }
            .alert("Couldn’t Save Story", isPresented: $failed) { Button("OK", role: .cancel) {} }
        }
    }

    private func save() {
        guard history.modelContext === context,
              PrivateChatVisibility.canAccess(botID: history.botID, folders: folders, isUnlocked: access?.isUnlocked == true)
        else { dismiss(); return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        history.storyTitle = trimmed.isEmpty ? nil : trimmed
        history.storyCover = cover
        do {
            try context.save()
            dismiss()
        } catch {
            context.rollback()
            failed = true
        }
    }
}
