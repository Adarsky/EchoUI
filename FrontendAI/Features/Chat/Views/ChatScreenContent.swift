import SwiftUI

struct ChatScreenContent: View {
    let model: ChatScreenModel
    let bindings: ChatScreenBindings
    let actions: ChatScreenActions

    @State private var autoScrollState = ChatAutoScrollState()
    @State private var scrollPhase: ScrollPhase = .idle
    @State private var scrollPosition = ScrollPosition(idType: ChatMessageScrollTarget.self, edge: .bottom)
    @State private var responseScrollTarget: ChatMessageScrollTarget?
    @State private var hasMeasuredResponse = false
    @State private var sendAnimation = ChatSendAnimationCoordinator()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.chatSendAnimationEnabled) private var sendAnimationEnabled
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                ScrollView {
                    ChatMessageStack(
                        rows: model.messages.map(ChatMessageRowSnapshot.init),
                        botName: model.botName,
                        availableWidth: messageWidth(in: geometry),
                        actions: anchoredMessageActions,
                        branch: model.branch,
                        openParentChat: actions.openParentChat,
                        sendAnimation: sendAnimation,
                        measuringTarget: responseScrollTarget,
                        onMeasuredTarget: { target, top in
                            scheduleResponseScroll(target, measuredTop: top)
                        }
                    )
                    .environment(\.chatAppearance, model.appearance)
                    .environment(\.isGenerating, model.composer.isGenerating)
                    .environment(\.chatSendAnimation, sendAnimation)
                    .padding(.horizontal, ChatScreenLayout.horizontalInset)
                    .padding(.top, topContentPadding(in: geometry))
                    .padding(.bottom, ChatScreenLayout.bottomContentPadding)
                    .coordinateSpace(name: ChatSendHistoryEffect.contentSpace)
                    .onGeometryChange(for: CGFloat.self) { geometry in
                        geometry.frame(in: .named(ChatSendHistoryEffect.viewportSpace)).minY
                    } action: { top in
                        sendAnimation.recordHistoryTop(top)
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { _ in
                        refreshScrollAfterLayout()
                    }
                }
                .accessibilityIdentifier("chat.messages")
                .scrollPosition($scrollPosition)
                .defaultScrollAnchor(.bottom, for: .initialOffset)
                .defaultScrollAnchor(.bottom, for: .alignment)
                .defaultScrollAnchor(autoScrollState.isFollowing ? .bottom : .top, for: .sizeChanges)
                .scrollDismissesKeyboard(.interactively)
                .scrollEdgeEffectStyle(.soft, for: .bottom)
                .onScrollGeometryChange(for: ChatScrollMetrics.self) { geometry in
                    ChatScrollMetrics(geometry: geometry)
                } action: { previous, current in
                    updateAutoScrollState(from: previous, to: current)
                }
                .onScrollGeometryChange(for: CGSize.self) { geometry in
                    CGSize(width: geometry.containerSize.width,
                           height: geometry.containerSize.height - geometry.contentInsets.top - geometry.contentInsets.bottom)
                } action: { _, _ in
                    // Keyboard/composer insets can change without a content-size change.
                    guard autoScrollState.isFollowing, !isUserScrolling, responseScrollTarget == nil else { return }
                    scrollPosition.scrollTo(edge: .bottom)
                }
                .onScrollPhaseChange { _, newPhase in
                    scrollPhase = newPhase
                    if newPhase == .tracking || newPhase == .interacting {
                        responseScrollTarget = nil
                        sendAnimation.cancel()
                    }
                }
                .onChange(of: responseScrollTarget) { _, target in
                    guard let target else { return }
                    // Bring a lazy replacement into view, then finish using its measured layout.
                    scheduleResponseScroll(target)
                }
                .onChange(of: model.historyID) { oldID, _ in
                    // Persisting the first send creates a history ID in this same screen.
                    guard oldID != nil || !model.messages.contains(where: sendAnimation.hides) else { return }
                    sendAnimation.cancel()
                    responseScrollTarget = nil
                    autoScrollState.resumeFollowing()
                    scrollPosition = ScrollPosition(idType: ChatMessageScrollTarget.self, edge: .bottom)
                }
                .overlay(alignment: .bottom) {
                    if autoScrollState.showsScrollToBottom {
                        ChatScrollToBottomButton(action: scrollToLatest)
                            .padding(.bottom, 8)
                            .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.9)))
                    }
                }
                .animation(.easeOut(duration: 0.18), value: autoScrollState.showsScrollToBottom)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                ChatComposerDock(
                    composer: model.composer,
                    bindings: bindings,
                    actions: actions.composer,
                    send: send,
                    hidesDepartingText: sendAnimation.hidesComposerText
                )
            }
            .coordinateSpace(name: ChatSendHistoryEffect.viewportSpace)
        }
        .background { ChatSendGeometryReader(onChange: sendAnimation.updateViewport) }
        .overlay {
            ChatSendAnimationOverlay(coordinator: sendAnimation)
                .environment(\.chatAppearance, model.appearance)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { sendAnimation.cancel() }
        }
        .onChange(of: reduceMotion) { _, _ in sendAnimation.cancel() }
        .onChange(of: dynamicTypeSize) { _, _ in sendAnimation.cancel() }
        .onChange(of: sendAnimationEnabled) { _, _ in sendAnimation.cancel() }
        .onDisappear {
            sendAnimation.cancel()
        }
        .sensoryFeedback(.impact(weight: .light, intensity: 0.45), trigger: model.completedResponseCount)
    }

    private func send(_ source: ChatSendSource?) {
        sendAnimation.prepare(source: source, existingMessageIDs: Set(model.messages.map(\.id)),
                              enabled: sendAnimationEnabled && !reduceMotion && autoScrollState.isFollowing && !isUserScrolling)
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) { actions.composer.send() }
        if !bindings.inputText.wrappedValue.isEmpty { sendAnimation.cancel() }
    }

    private var anchoredMessageActions: ChatScreenActions.Messages {
        .init(regenerate: regenerate, switchVariant: switchVariant,
              edit: actions.messages.edit, delete: actions.messages.delete, branch: actions.messages.branch)
    }

    private func regenerate(_ message: ChatMessageModel) {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            let previousIndex = message.currentIndex
            actions.messages.regenerate(message)
            guard message.currentIndex != previousIndex else { return }
            hasMeasuredResponse = false
            scrollPosition = ScrollPosition(idType: ChatMessageScrollTarget.self)
            // Replace the old scroll target in the same layout transaction as the shorter row.
            if message.id == model.messages.last?.id {
                autoScrollState.resumeFollowing()
            } else {
                autoScrollState.pauseFollowing()
            }
            // The top is known even when a lazy row's old estimated bottom is stale.
            responseScrollTarget = message.scrollTarget
        }
    }

    private func switchVariant(_ id: UUID, _ offset: Int) {
        guard let message = model.messages.first(where: { $0.id == id }) else { return }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            let previousIndex = message.currentIndex
            actions.messages.switchVariant(id, offset)
            guard message.currentIndex != previousIndex else { return }
            hasMeasuredResponse = false
            scrollPosition = ScrollPosition(idType: ChatMessageScrollTarget.self)
            autoScrollState.pauseFollowing()
            responseScrollTarget = message.scrollTarget
        }
    }

    private func scrollToLatest() {
        responseScrollTarget = nil
        autoScrollState.resumeFollowing()
        withAnimation(reduceMotion ? nil : .smooth(duration: ChatScreenLayout.scrollAnimationDuration)) {
            scrollPosition.scrollTo(edge: .bottom)
        }
    }

    private func scheduleResponseScroll(
        _ target: ChatMessageScrollTarget,
        measuredTop: CGFloat? = nil
    ) {
        DispatchQueue.main.async {
            guard responseScrollTarget == target else { return }
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                if let measuredTop {
                    // An ID can still resolve against a lazy row's previous height.
                    // Use its measured content position once the replacement exists.
                    hasMeasuredResponse = true
                    scrollPosition.scrollTo(y: measuredTop)
                } else {
                    scrollPosition.scrollTo(id: target, anchor: .top)
                }
            }
            // Keep a selected variant anchored through subsequent lazy-layout corrections.
            // Regeneration returns to following once the new row has been measured.
            if measuredTop != nil, autoScrollState.isFollowing { responseScrollTarget = nil }
        }
    }

    private func refreshScrollAfterLayout() {
        guard !isUserScrolling else { return }
        if let responseScrollTarget {
            if !hasMeasuredResponse {
                scrollPosition.scrollTo(id: responseScrollTarget, anchor: .top)
            }
        } else if autoScrollState.isFollowing {
            scrollPosition.scrollTo(edge: .bottom)
        }
    }

    private func messageWidth(in geometry: GeometryProxy) -> CGFloat {
        max(1, geometry.size.width - ChatScreenLayout.horizontalInset * 2)
    }

    private func topContentPadding(in geometry: GeometryProxy) -> CGFloat {
        geometry.safeAreaInsets.top + ChatScreenLayout.topContentSpacing
    }

    private var isUserScrolling: Bool {
        switch scrollPhase {
        case .tracking, .interacting, .decelerating:
            true
        case .idle, .animating:
            false
        }
    }

    private func updateAutoScrollState(from previous: ChatScrollMetrics, to current: ChatScrollMetrics) {
        autoScrollState.update(
            from: previous,
            to: current,
            isUserScrolling: isUserScrolling,
            bottomThreshold: ChatScreenLayout.bottomStickinessThreshold
        )
    }
}

private struct ChatMessageStack: View {
    let rows: [ChatMessageRowSnapshot]
    let botName: String
    let availableWidth: CGFloat
    let actions: ChatScreenActions.Messages
    let branch: ChatBranchMarker?
    let openParentChat: () -> Void
    let sendAnimation: ChatSendAnimationCoordinator
    let measuringTarget: ChatMessageScrollTarget?
    let onMeasuredTarget: (ChatMessageScrollTarget, CGFloat) -> Void

    var body: some View {
        let historyStartY = sendAnimation.historyStartY
        LazyVStack(alignment: .leading, spacing: ChatScreenLayout.messageSpacing) {
            if let branch, !rows.contains(where: { $0.message.id == branch.afterMessageID }) {
                // Older branches have no persisted fork point. Keep their origin accessible.
                ChatBranchUI(date: branch.date, action: openParentChat)
                    .modifier(ChatSendHistoryEffect(startY: historyStartY))
            }
            ForEach(rows) { row in
                let rowID = row.id
                let isNew = sendAnimation.isNewHistoryRow(row.message.id)
                MessageRow(
                    msg: row.message,
                    availableWidth: availableWidth,
                    botName: botName,
                    regenerate: actions.regenerate,
                    switchVariant: actions.switchVariant,
                    onEdit: actions.edit,
                    onDelete: actions.delete,
                    onBranch: actions.branch
                )
                .id(row.id)
                // The outgoing bubble needs its final coordinates, and the new
                // typing indicator fades in at its final position as history moves.
                .modifier(ChatSendHistoryEffect(startY: isNew ? nil : historyStartY))
                .opacity(isNew && !row.message.isUser ? 0 : 1)
                .onGeometryChange(for: CGFloat?.self) { geometry in
                    // Measure only the replacement; ignore subpixel layout noise.
                    guard measuringTarget == rowID, geometry.size.height > 0 else { return nil }
                    return geometry.frame(in: .named(ChatSendHistoryEffect.contentSpace)).minY.rounded()
                } action: { top in
                    if let top { onMeasuredTarget(row.id, top) }
                }

                if let branch, row.message.id == branch.afterMessageID {
                    ChatBranchUI(date: branch.date, action: openParentChat)
                        .modifier(ChatSendHistoryEffect(startY: historyStartY))
                }
            }
        }
        .scrollTargetLayout()
        // Keep lazy layout changes from changing the scroll content's horizontal extent.
        .frame(width: availableWidth, alignment: .leading)
    }
}

private struct ChatComposerDock: View {
    let composer: ChatScreenModel.Composer
    let bindings: ChatScreenBindings
    let actions: ChatScreenActions.Composer
    let send: (ChatSendSource?) -> Void
    let hidesDepartingText: Bool
    @State private var measuredHeight: CGFloat = 44

    var body: some View {
        ChatInputBar(
            inputText: bindings.inputText,
            isGenerating: composer.isGenerating,
            isThinking: composer.isThinking,
            sendButtonStyle: composer.sendButtonStyle,
            placeholder: composer.placeholder,
            onSend: send,
            onStop: actions.stop,
            onMeasuredHeightChange: { height in
                if abs(measuredHeight - height) > 0.5 { measuredHeight = height }
            },
            hidesDepartingText: hidesDepartingText
        )
        .frame(height: measuredHeight)
        .padding(.vertical, ChatScreenLayout.composerVerticalPadding)
    }
}

private enum ChatScreenLayout {
    static let horizontalInset: CGFloat = 15
    static let messageSpacing: CGFloat = 12
    static let topContentSpacing: CGFloat = 12
    static let bottomContentPadding: CGFloat = 8
    static let composerVerticalPadding: CGFloat = 8
    static let bottomStickinessThreshold: CGFloat = 24
    static let scrollAnimationDuration: TimeInterval = 0.32
}
