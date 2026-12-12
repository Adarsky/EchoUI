import SwiftUI

struct ChatScreenView: View {
    let model: ChatScreenModel
    let bindings: ChatScreenBindings
    let actions: ChatScreenActions

    @State private var deletion: ChatMessageDeletion?
    @State private var deletionGeometry = ChatDeletionGeometry()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isSelecting = bindings.selectedMessageIDs != nil
        let animation: Animation = reduceMotion ? .easeOut(duration: 0.15) : .smooth(duration: 0.27)
        ChatKeyboardHost(
            content: ChatScreenContent(model: model, bindings: bindings, actions: actions,
                                       deletion: deletion, deletionGeometry: deletionGeometry,
                                       deleteMessages: deleteMessages, finishDeletion: finishDeletion)
                .ignoresSafeArea(.container, edges: .horizontal)
        )
        .ignoresSafeArea(.container)
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .navigationBarBackButtonHidden(isSelecting)
        .toolbar {
            if let selectedIDs = bindings.selectedMessageIDs {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { bindings.selectedMessageIDs = nil }
                        .accessibilityIdentifier("chat.selection.cancel")
                }
                ToolbarItem(placement: .principal) {
                    Text("\(selectedIDs.count) selected")
                        .font(.headline)
                        .monospacedDigit()
                        .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(selectedIDs.count)))
                        .animation(animation, value: selectedIDs.count)
                        .accessibilityIdentifier("chat.selection.count")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Delete Selected Messages", systemImage: "trash") {
                        ChatDeleteConfirmationButton(messageCount: selectedIDs.count) {
                            deleteMessages(selectedIDs)
                        }
                    }
                    .tint(.red)
                    .disabled(selectedIDs.isEmpty || model.composer.isGenerating)
                    .accessibilityIdentifier("chat.selection.delete")
                }
            }
        }
        .onDisappear { deletion = nil }
    }

    private func deleteMessages(_ ids: Set<UUID>) {
        guard actions.messages.delete(ids) else { return }
        // The screen model still describes the visible, pre-save rows in this event.
        deletion = ChatMessageDeletion(model: model, removedIDs: ids, geometry: deletionGeometry, wasSelecting: bindings.selectedMessageIDs != nil,
                                       reduceMotion: reduceMotion)
        bindings.selectedMessageIDs = nil
    }

    private func finishDeletion(_ id: UUID) {
        if deletion?.id == id { deletion = nil }
    }
}
