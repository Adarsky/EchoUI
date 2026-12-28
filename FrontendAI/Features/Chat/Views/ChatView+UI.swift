import SwiftUI
import UIKit

extension ChatView {
    var messagesScrollView: some View {
        ChatScreenView(
            model: chatScreenModel,
            bindings: chatScreenBindings,
            actions: chatScreenActions
        )
    }

    private var chatScreenModel: ChatScreenModel {
        ChatScreenModel(
            messages: messages,
            botName: bot.name,
            appearance: activeChatAppearance,
            composer: ChatScreenModel.Composer(
                isGenerating: isGenerating,
                isThinking: isThinking,
                placeholder: "Message \(bot.name)",
                attachments: attachmentDraft
            ),
            completedResponseCount: completedResponseCount,
            historyID: currentHistory?.historyID,
            branch: ChatBranchMarker(history: currentHistory),
            jump: jump
        )
    }

    private var chatScreenBindings: ChatScreenBindings {
        ChatScreenBindings(
            inputText: $inputText,
            selectedMessageIDs: $selectedMessageIDs
        )
    }

    private var chatScreenActions: ChatScreenActions {
        let generateResponse: (() -> Void)? = messages.last?.isUser == true ? { generateResponseToLastMessage() } : nil
        return ChatScreenActions(
            messages: ChatScreenActions.Messages(
                regenerate: regenerateMessage,
                switchVariant: switchVariant,
                edit: { _ in saveChatHistory() },
                delete: deleteMessages,
                branch: branchChat,
                bookmark: { toggleBookmark($0) },
                isBookmarked: { id in
                    currentHistory?.messages.first { $0.id == id }?.bookmarkedAt != nil
                }
            ),
            composer: ChatScreenActions.Composer(
                send: sendMessage,
                stop: stopGeneration,
                generateResponse: generateResponse
            ),
            openParentChat: openParentChat
        )
    }

    var chatBackground: some View {
        ChatWallpaperBackground(appearance: activeChatAppearance, revision: chatAppearanceRevision)
            .id(activeChatAppearance.wallpaperPath)
            // Switching stories must not carry a dissolving wave into an idle chat.
            .id(currentHistory?.persistentModelID)
    }

    @MainActor
    func toggleBookmark(_ message: ChatMessageModel) {
        guard !isGenerating, canAccessCurrentChat, messages.contains(where: { $0 === message }),
              saveChatHistory(), let history = currentHistory,
              let saved = history.messages.first(where: { $0.id == message.id }) else { return }
        let add = saved.bookmarkedAt == nil
        do {
            try ChatMoment(history: history, message: saved).setBookmark(add, variant: message.currentIndex, context: modelContext)
            toasts.show(ChatNotification(
                kind: .success, title: add ? "Message bookmarked" : "Bookmark removed",
                message: nil, symbolName: add ? "bookmark.fill" : "bookmark.slash"
            ))
        } catch {
            toasts.show(.error("Couldn’t update bookmark", message: "Please try again."))
        }
    }

    @MainActor
    func openBookmark(_ destination: StoryDestination) {
        guard canAccessCurrentChat, destination.botID == botID, let id = destination.historyID else { return }
        if currentHistory?.persistentModelID == id {
            jump = ChatJump.target(destination, in: messages)
        } else {
            // The outgoing turn is already saved. Leave the live reply with
            // its history, just as when navigating back to the chat list.
            if isGenerating { replySession = nil }
            else if !saveChatHistory() { return }
            pendingDestination = destination
            loadHistory(preferredID: id)
        }
        showCharacterProfile = false
    }

    var currentChatAppearanceID: String? {
        ChatAppearanceStore.chatID(botID: botID, historyID: currentHistory?.historyID, firstMessageID: messages.first?.id)
    }

    var currentChatTokenCount: Int {
        let server = apiManager.selectedServer
        let length = attachmentDestination.flatMap { apiManager.modelCapabilities.cached($0.model)?.contextLength }
        let payload = ChatConversationContext.payload(messages: messages, systemPrompt: currentSystemPrompt,
            memory: currentHistory?.contextMemory(for: server?.attachmentScope), contextLength: length)
        return ChatConversationContext.tokenEstimate(payload)
    }

    @MainActor
    func refreshActiveAppearance() {
        activeChatAppearance = ChatAppearanceStore.resolved(
            botID: botID,
            chatID: ChatAppearanceStore.migrateChatID(botID: botID, historyID: currentHistory?.historyID,
                                                       firstMessageID: messages.first?.id)
        )
    }

    // MARK: - Header helpers
    func startNewChatTapped() {
        attachmentDraft.showsMenu = false
        choosingInitialStory = false
        if personas.isEmpty && currentBotModel?.scenarios.isEmpty != false {
            performStartNewChat()
            return
        }
        showPersonaPickerForNewChat = true
    }

    func performStartNewChat(persona: PersonaModel? = nil, hasPersonaOverride: Bool = false) {
        guard !isLoadingHistory, !historyLoadFailed, canAccessCurrentChat else { return }
        if isGenerating {
            cancelGeneration()
        }
        guard saveChatHistory() else { return }
        resetConversation(persona: persona, hasPersonaOverride: hasPersonaOverride)
        toasts.show(.newChat)
    }

    @MainActor
    func setActiveChatPersona(_ persona: PersonaModel?) {
        chatPersonaID = persona?.id
        hasChatPersonaOverride = true
        saveChatHistory()
    }

    @MainActor
    func clearChatPersonaOverride() {
        chatPersonaID = nil
        hasChatPersonaOverride = false
        saveChatHistory()
    }

}

private struct ChatWallpaperBackground: View {
    let appearance: ChatAppearanceSnapshot
    let revision: Int
    @State private var image: UIImage?

    init(appearance: ChatAppearanceSnapshot, revision: Int) {
        self.appearance = appearance
        self.revision = revision
        _image = State(initialValue: ChatWallpaperStore.cachedImage(for: appearance.wallpaperPath))
    }

    var body: some View {
        GeometryReader { geo in
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .blur(radius: appearance.wallpaperBlurEnabled ? appearance.clampedWallpaperBlurRadius : 0)
                    .clipped()
                    .overlay(Color.black.opacity(appearance.clampedWallpaperTintOpacity))
            } else {
                Color(.systemBackground)
            }
        }
        .overlay {
            ChatGenerationDots(wallpaper: image, tint: appearance.clampedWallpaperTintOpacity)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .task(id: revision) {
            let loaded = await ChatWallpaperStore.loadImageForDisplay(from: appearance.wallpaperPath)
            guard !Task.isCancelled else { return }
            image = loaded
        }
    }
}
