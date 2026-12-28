import SwiftUI
import UIKit

struct MessageRow: View {
    @ObservedObject var msg: ChatMessageModel

    let regenerate: (ChatMessageModel) -> Void
    let switchVariant: (UUID, Int) -> Void
    let onEdit: (UUID) -> Void
    let onDelete: (UUID) -> Void
    let onBranch: ((UUID) -> Void)?
    let onBookmark: ((ChatMessageModel) -> Void)?
    let isBookmarked: (UUID) -> Bool
    let isSelected: Bool?
    let onSelect: ((UUID) -> Void)?
    let availableWidth: CGFloat
    let botName: String
    let deletionProgress: CGFloat
    @Environment(\.chatAppearance) private var chatAppearance
    @Environment(\.chatClipboard) private var clipboard
    @Environment(\.isGenerating) private var isGenerating
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct EditSession: Identifiable {
        let id = UUID()
        let text: String
        let isUser: Bool
    }

    @State private var editSession: EditSession?
    @State private var regenerateRotationTurns = 0

    init(
        msg: ChatMessageModel,
        availableWidth: CGFloat = 390,
        botName: String = "Bot",
        regenerate: @escaping (ChatMessageModel) -> Void,
        switchVariant: @escaping (UUID, Int) -> Void,
        onEdit: @escaping (UUID) -> Void = { _ in },
        onDelete: @escaping (UUID) -> Void,
        onBranch: ((UUID) -> Void)? = nil,
        onBookmark: ((ChatMessageModel) -> Void)? = nil,
        isBookmarked: @escaping (UUID) -> Bool = { _ in false },
        isSelected: Bool? = nil,
        onSelect: ((UUID) -> Void)? = nil,
        deletionProgress: CGFloat = 0
    ) {
        self.msg = msg
        self.availableWidth = max(1, availableWidth)
        self.botName = botName
        self.regenerate = regenerate
        self.switchVariant = switchVariant
        self.onEdit = onEdit
        self.onDelete = onDelete
        self.onBranch = onBranch
        self.onBookmark = onBookmark
        self.isBookmarked = isBookmarked
        self.isSelected = isSelected
        self.onSelect = onSelect
        self.deletionProgress = deletionProgress
    }

    var body: some View {
        let fullWidth = chatAppearance.usesFullWidthLayout(isUser: msg.isUser)
        let alignsTrailing = msg.isUser && !fullWidth
        let isWaitingForResponse = msg.isWaitingForResponse
        HStack(alignment: .top) {
            if let isSelected {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                    .frame(minHeight: 44)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(x: -12)))
            }

            if alignsTrailing { Spacer(minLength: sideSpacerMinLength(for: true)) }

            VStack(alignment: alignsTrailing ? .trailing : .leading, spacing: 6) {
                if !msg.isUser, msg.hasThinkingContent {
                    ChatMessageContextMenu(menu: {
                        guard msg.content.isEmpty, msg.failure == nil, !isGenerating, !msg.isStreaming else { return nil }
                        return messageMenu(includesCopyAndEdit: false)
                    }) {
                        ThinkingField(msg: msg)
                    }
                    .scaleEffect(deletionScale)
                    .transition(panelTransition)
                }

                if isWaitingForResponse {
                    TypingIndicator()
                        .chatEmbeddedText()
                        .modifier(ChatReadingText(enabled: fullWidth || chatAppearance.botBubbleTransparent))
                        .padding(fullWidth ? .vertical : .all, ChatMessageBubble.contentInset)
                        .background(
                            fullWidth ? Color.clear : bubbleFillColor(for: false),
                            in: RoundedRectangle(cornerRadius: bubbleCornerRadius(for: false), style: .continuous)
                        )
                        .scaleEffect(deletionScale)
                        .frame(maxWidth: maxBubbleWidth(for: false), alignment: .leading)
                } else if !msg.content.isEmpty || msg.isUser {
                    ChatMessageContextMenu(menu: { messageMenu(includesCopyAndEdit: true) }) {
                        messageContent(alignsTrailing: alignsTrailing)
                    }
                    .id(msg.currentIndex)
                    .modifier(ChatMessageSendEffect(message: msg))
                    .modifier(ChatMessageSelectionJiggle(isActive: isSelected == true && onSelect != nil && !reduceMotion))
                    .scaleEffect(deletionScale)
                    .frame(maxWidth: maxBubbleWidth(for: msg.isUser), alignment: alignsTrailing ? .trailing : .leading)
                }

                if !msg.isUser, let failure = msg.failure {
                    ChatMessageContextMenu(menu: { messageMenu(includesCopyAndEdit: false) }) {
                        ErrorMessage(
                            failure: failure,
                            isRetryDisabled: isGenerating || msg.isStreaming,
                            retry: retryFailedResponse
                        )
                    }
                    .id(failure)
                    .scaleEffect(deletionScale)
                    .frame(maxWidth: maxBubbleWidth(for: false), alignment: .leading)
                    .transition(ErrorMessage.appearanceTransition(reduceMotion: reduceMotion))
                }

                if msg.isStreaming, !msg.content.isEmpty, !isWaitingForResponse {
                    // This scrollable buffer stays in place if the reader pauses following.
                    ChatResponseControls.ReservedSpace()
                        .padding(.top, 2)
                } else if msg.showsAssistantControls, isSelected == nil {
                    ChatResponseControls(
                        currentIndex: msg.currentIndex,
                        variantCount: msg.variantCount,
                        showsRegenerate: msg.failure == nil,
                        isDisabled: isGenerating,
                        regenerateRotation: Double(regenerateRotationTurns) * 360,
                        previous: showPreviousVariant,
                        next: showNextVariant,
                        regenerate: regenerateResponse
                    )
                    .modifier(ChatReadingText(enabled: fullWidth || chatAppearance.botBubbleTransparent))
                    .scaleEffect(deletionScale)
                    .padding(.leading, fullWidth ? 0 : ChatMessageBubble.contentInset)
                    .padding(.top, 2)
                    .transition(panelTransition)
                }
            }
            .frame(maxWidth: .infinity,
                   alignment: alignsTrailing ? .trailing : .leading)

            if !msg.isUser && !fullWidth { Spacer(minLength: sideSpacerMinLength(for: false)) }
        }
        .animation(.easeOut(duration: 0.15), value: msg.currentIndex)
        .animation(panelAnimation, value: msg.hasThinkingContent)
        .animation(panelAnimation, value: msg.showsAssistantControls)
        .animation(
            ErrorMessage.appearanceAnimation(reduceMotion: reduceMotion),
            value: msg.failure
        )
        .frame(width: availableWidth, alignment: alignsTrailing ? .trailing : .leading)
        .allowsHitTesting(isSelected == nil)
        .accessibilityElement(children: .contain)
        .accessibilityHint(msg.isUser ? "User's message" : "Bot's message")
        .accessibilityHidden(isSelected != nil)
        .overlay {
            if let isSelected, let onSelect {
                Button {
                    onSelect(msg.id)
                } label: {
                    Color.clear.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(msg.isUser ? "You" : botName), \(selectionDescription)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("chat.selection.\(msg.id)")
            }
        }
        .sheet(item: $editSession) { session in
            EditMessageSheet(
                text: session.text,
                isUser: session.isUser,
                botName: botName,
                onSave: { newText in
                    guard !isGenerating, !msg.isStreaming else { return }
                    msg.replaceCurrentVariant(with: newText)
                    onEdit(msg.id)
                }
            )
        }
    }

    @ViewBuilder
    private func messageContent(alignsTrailing: Bool) -> some View {
        if msg.attachments.isEmpty {
            ChatMessageBubble(message: msg)
        } else {
            // Keep a single message for selection and long press, with only the caption
            // and documents inside the bubble. A photo-only message needs no empty tail.
            let files = msg.attachments.map { ChatMediaReference(messageID: msg.id, file: $0) }
            let photos = files.filter { $0.file.kind == .image }
            let documents = files.filter { $0.file.kind != .image }
            VStack(alignment: alignsTrailing ? .trailing : .leading, spacing: 7) {
                if !photos.isEmpty {
                    MessagePhotoStack(photos: photos, alignsTrailing: alignsTrailing)
                }
                if !documents.isEmpty || !msg.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ChatMessageBubble(message: msg, documents: documents)
                }
            }
        }
    }

    private func messageMenu(includesCopyAndEdit: Bool) -> UIMenu {
        let disabled: UIMenuElement.Attributes = isGenerating || msg.isStreaming ? .disabled : []
        var actions: [UIMenuElement] = []
        if includesCopyAndEdit && !msg.content.isEmpty {
            actions.append(UIAction(title: String(localized: "Copy"), image: UIImage(systemName: "doc.on.doc")) { _ in
                clipboard.copy(msg.content)
            })
            actions.append(UIAction(
                title: String(localized: "Edit"),
                image: UIImage(systemName: "pencil"),
                attributes: disabled
            ) { _ in
                editSession = EditSession(text: msg.content, isUser: msg.isUser)
            })
        }
        if includesCopyAndEdit, msg.failure == nil, let onBookmark {
            let saved = isBookmarked(msg.id)
            let action = UIAction(
                title: saved ? String(localized: "Remove Bookmark") : String(localized: "Bookmark"),
                image: UIImage(systemName: saved ? "bookmark.slash" : "bookmark"),
                attributes: disabled
            ) { _ in onBookmark(msg) }
            action.accessibilityIdentifier = "chat.bookmark"
            actions.append(action)
        }
        if !msg.isUser, let onBranch {
            actions.append(UIAction(
                title: String(localized: "Branch to New Chat"),
                image: UIImage(systemName: "arrow.turn.down.right"),
                attributes: disabled
            ) { _ in
                onBranch(msg.id)
            })
        }

        var selectionActions: [UIMenuElement] = []
        if let onSelect {
            let select = UIAction(title: String(localized: "Select"), image: UIImage(systemName: "checkmark.circle")) { _ in
                onSelect(msg.id)
            }
            select.accessibilityIdentifier = "chat.selection.start"
            selectionActions.append(select)
        }
        let confirm = UIAction(
            title: String(localized: "Delete from This Chat"),
            attributes: disabled.union(.destructive)
        ) { _ in
            onDelete(msg.id)
        }
        confirm.accessibilityIdentifier = "chat.delete.confirm"
        selectionActions.append(UIMenu(
            title: String(localized: "Delete"),
            image: UIImage(systemName: "trash"),
            options: .destructive,
            children: [confirm]
        ))
        actions.append(UIMenu(options: .displayInline, children: selectionActions))
        return UIMenu(children: actions)
    }

    // Scale each surface around its own center before the alignment frame adds empty space.
    private var deletionScale: CGFloat {
        reduceMotion ? 1 : 1 / (1 + 0.24 * deletionProgress)
    }

    private var selectionDescription: String {
        if !msg.content.isEmpty { return msg.content }
        if let failure = msg.failure { return failure.title }
        if msg.hasThinkingContent { return msg.thinkingStatusText }
        return msg.isWaitingForResponse ? "Waiting for response" : "Message"
    }

    private var panelTransition: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 6))
    }

    private var panelAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .smooth(duration: 0.28)
    }

    private func showPreviousVariant() {
        switchVariant(msg.id, -1)
    }

    private func showNextVariant() {
        switchVariant(msg.id, 1)
    }

    private func regenerateResponse() {
        if !reduceMotion {
            withAnimation(.easeInOut(duration: 0.35)) {
                regenerateRotationTurns += 1
            }
        }
        regenerate(msg)
    }

    private func retryFailedResponse() {
        regenerate(msg)
    }

    private var userConfiguredColor: Color {
        ChatAppearanceColor.makeColor(
            red: chatAppearance.userBubbleRed,
            green: chatAppearance.userBubbleGreen,
            blue: chatAppearance.userBubbleBlue,
            opacity: chatAppearance.userBubbleOpacity
        )
    }

    private var botConfiguredColor: Color {
        ChatAppearanceColor.makeColor(
            red: chatAppearance.botBubbleRed,
            green: chatAppearance.botBubbleGreen,
            blue: chatAppearance.botBubbleBlue,
            opacity: chatAppearance.botBubbleOpacity
        )
    }

    private func bubbleFillColor(for isUser: Bool) -> Color {
        if isUser {
            return chatAppearance.userBubbleTransparent ? .clear : userConfiguredColor
        }
        return chatAppearance.botBubbleTransparent ? .clear : botConfiguredColor
    }

    private func bubbleCornerRadius(for isUser: Bool) -> CGFloat {
        CGFloat(
            isUser
                ? chatAppearance.clampedUserMessageBubbleCornerRadius
                : chatAppearance.clampedBotMessageBubbleCornerRadius
        )
    }

    private func maxBubbleWidth(for isUser: Bool) -> CGFloat {
        availableWidth * (isUser ? clampedUserMessageBubbleWidthRatio : clampedBotMessageBubbleWidthRatio)
    }

    private func sideSpacerMinLength(for isUser: Bool) -> CGFloat {
        widthRatio(for: isUser) >= 1.0 ? 0 : 40
    }

    private func widthRatio(for isUser: Bool) -> CGFloat {
        isUser ? clampedUserMessageBubbleWidthRatio : clampedBotMessageBubbleWidthRatio
    }

    private var clampedUserMessageBubbleWidthRatio: CGFloat {
        CGFloat(chatAppearance.clampedUserMessageBubbleWidthRatio)
    }

    private var clampedBotMessageBubbleWidthRatio: CGFloat {
        CGFloat(chatAppearance.clampedBotMessageBubbleWidthRatio)
    }
}

private struct MessageRowPreviewHost: View {
    @StateObject private var message: ChatMessageModel

    init(message: ChatMessageModel) {
        _message = StateObject(wrappedValue: message)
    }

    var body: some View {
        MessageRow(
            msg: message,
            regenerate: { _ in },
            switchVariant: { _, _ in },
            onDelete: { _ in }
        )
        .padding()
        .background(Color(.systemBackground))
    }
}

#Preview("Assistant Message") {
    MessageRowPreviewHost(
        message: ChatMessageModel(
            content: "Here is a quick summary of your request.",
            isUser: false
        )
    )
}

#Preview("User Message") {
    MessageRowPreviewHost(
        message: ChatMessageModel(
            content: "Can you add a preview to MessageRow?",
            isUser: true
        )
    )
}

#Preview("Bot Thinking") {
    MessageRowPreviewHost(
        message: ChatMessageModel(
            content: "<think>Reviewing your prompt and outlining the answer structure before responding.</think>Here is the bot response after thinking mode finishes.",
            isUser: false
        )
    )
}

#Preview("Assistant Divider") {
    MessageRowPreviewHost(
        message: ChatMessageModel(
            content: "First section\n---\nSecond section with **Markdown**.",
            isUser: false
        )
    )
}

#Preview("Assistant Blank Line Collapse") {
    MessageRowPreviewHost(
        message: ChatMessageModel(
            content: "First section\n\nSecond section with **Markdown**.",
            isUser: false
        )
    )
}
