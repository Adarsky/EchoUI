import SwiftData
import SwiftUI

struct ChatArchiveView: View {
    let scope: ChatArchiveScope
    let openChat: (UUID) -> Void

    @EnvironmentObject private var apiManager: APIManager
    @Query private var bots: [BotModel]
    @Query private var folders: [ChatFolder]
    @Query private var histories: [ChatHistory]
    @Environment(\.modelContext) private var modelContext
    @Environment(PrivateChatAccess.self) private var privateChatAccess
    @State private var showsRestoreError = false

    var body: some View {
        let archived = scope.archivedBots(from: bots, folders: folders, isPrivateAccessUnlocked: privateChatAccess.isUnlocked)
        let order = ChatListOrdering(bots: archived, histories: histories)
        let archivedBots = order.byLastConversation(archived)

        List {
            ForEach(archivedBots) { bot in
                let preview = order.preview(for: bot)
                Button {
                    openChat(bot.id)
                } label: {
                    ChatListRow(
                        title: bot.name,
                        subtitle: preview.subtitle,
                        date: preview.dateText,
                        isPinned: false,
                        draft: ChatDraftStore.loadDraft(for: bot.id),
                        isGenerating: apiManager.replySessions.isGenerating(for: bot.id),
                        avatarImage: bot.avatarImage
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .leading, allowsFullSwipe: false) {
                    restoreButton(for: bot)
                }
                .contextMenu {
                    restoreButton(for: bot)
                }
            }
        }
        .listStyle(.plain)
        .accessibilityIdentifier("home.archive.list")
        .overlay {
            if archivedBots.isEmpty {
                ContentUnavailableView(
                    "No Archived Chats",
                    systemImage: "archivebox",
                    description: Text("Archived chats will appear here.")
                )
                .allowsHitTesting(false)
            }
        }
        .background(.background)
        .navigationTitle("Archived Chats")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .environment(\.colorScheme, .dark)
        .alert("Could Not Restore Chat", isPresented: $showsRestoreError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The chat is still archived. Try again.")
        }
    }

    private func restoreButton(for bot: BotModel) -> some View {
        Button("Restore from Archive", systemImage: "arrow.uturn.backward") {
            restoreChat(bot)
        }
        .tint(.indigo)
        .accessibilityIdentifier("chat.archive.restore")
    }

    private func restoreChat(_ bot: BotModel) {
        let isPrivateAccessUnlocked = privateChatAccess.isUnlocked
        // A context menu can remain open while the app loses private access.
        guard PrivateChatVisibility.canAccess(botID: bot.id, folders: folders, isUnlocked: isPrivateAccessUnlocked) else {
            return
        }
        bot.isArchived = false
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            showsRestoreError = true
        }
    }
}
