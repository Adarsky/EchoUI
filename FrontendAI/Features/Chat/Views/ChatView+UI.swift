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
                sendButtonStyle: currentInputBarSendButtonStyle,
                placeholder: "Message \(bot.name)"
            ),
            completedResponseCount: completedResponseCount,
            historyID: currentHistory?.historyID,
            branch: ChatBranchMarker(history: currentHistory)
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
                branch: branchChat
            ),
            composer: ChatScreenActions.Composer(
                send: sendMessage,
                stop: stopGeneration,
                generateResponse: generateResponse
            ),
            openParentChat: openParentChat
        )
    }

    var navigationHeaderBar: some View {
        ChatHeaderBar(
            bot: bot,
            isGenerating: isGenerating,
            showCharacterProfile: $showCharacterProfile
        )
        .frame(maxWidth: 280)
    }

    var currentInputBarSendButtonStyle: ChatInputBarSendButtonStyle {
        ChatInputBarSendButtonStyle.value(
            from: UserDefaults.standard.string(forKey: ChatInputBarStorageKeys.sendButtonStyle)
                ?? ChatInputBarSendButtonStyle.defaultValue.rawValue
        )
    }

    func resetInitialMessagePositioning() {
        hasPositionedInitialMessages = false
        isPositioningInitialMessages = false
    }

    var chatBackground: some View {
        ChatWallpaperBackground(appearance: activeChatAppearance, revision: chatAppearanceRevision)
            .id(activeChatAppearance.wallpaperPath)
    }

    var currentChatAppearanceID: String? {
        ChatAppearanceStore.chatID(botID: botID, firstMessageID: messages.first?.id)
    }

    var currentChatTokenCount: Int {
        let systemPromptTokens = TokenUsageEstimator.estimatedTokenCount(for: currentSystemPrompt)
        let contextMessages = messages.suffix(maxContextMessages)
        let messageTokens = contextMessages.reduce(0) {
            $0 + TokenUsageEstimator.estimatedTokenCount(for: $1)
        }
        let greetingTokens = shouldInjectGreetingIntoPayload ? TokenUsageEstimator.estimatedTokenCount(for: currentGreeting) : 0

        return systemPromptTokens + greetingTokens + messageTokens
    }

    var currentTokenWindow: Int? {
        guard
            let selectedServer = apiManager.selectedServer,
            selectedServer.type == .openrouter
        else {
            return nil
        }

        let selectedModelID = CharacterGenerationSettings.resolvedModel(
            for: currentBotModel,
            server: selectedServer
        )
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard !selectedModelID.isEmpty else { return nil }

        return APIModelCatalogCache
            .cachedOpenRouterModels(for: selectedServer.baseURL)?
            .first { $0.id.lowercased() == selectedModelID }?
            .contextLength
    }

    private var shouldInjectGreetingIntoPayload: Bool {
        !currentGreeting.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !messages.suffix(maxContextMessages).contains {
                !$0.isUser && CharacterTextFormatting.normalized($0.content) == currentGreeting
            }
    }

    @MainActor
    func refreshActiveAppearance() {
        activeChatAppearance = ChatAppearanceStore.resolved(
            botID: botID,
            chatID: currentChatAppearanceID
        )
    }

    // MARK: - Header helpers
    func startNewChatTapped() {
        if personas.isEmpty {
            performStartNewChat()
            return
        }
        showPersonaPickerForNewChat = true
    }

    func performStartNewChat(persona: PersonaModel? = nil, hasPersonaOverride: Bool = false) {
        guard !isLoadingHistory, !historyLoadFailed, canAccessCurrentChat else { return }
        if isGenerating {
            stopGeneration()
        }
        guard saveChatHistory() else { return }
        resetInitialMessagePositioning()
        messages = initialMessages
        currentHistory = nil
        chatPersonaID = persona?.id
        self.hasChatPersonaOverride = hasPersonaOverride
        notification = .newChat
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
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .task(id: revision) {
            let loaded = await ChatWallpaperStore.loadImageForDisplay(from: appearance.wallpaperPath)
            guard !Task.isCancelled else { return }
            image = loaded
        }
    }
}
