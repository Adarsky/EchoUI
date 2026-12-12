import SwiftUI

struct ChatScreenContent: View {
    let model: ChatScreenModel
    let bindings: ChatScreenBindings
    let actions: ChatScreenActions
    let deletion: ChatMessageDeletion?
    let deletionGeometry: ChatDeletionGeometry
    let deleteMessages: (Set<UUID>) -> Void
    let finishDeletion: (UUID) -> Void

    @State private var autoScrollState = ChatAutoScrollState()
    @State private var scrollPhase: ScrollPhase = .idle
    @State private var scrollPosition = ScrollPosition(idType: ChatMessageScrollTarget.self, edge: .bottom)
    @State private var scrollTop: CGFloat = 0
    @State private var scrollLayout: ChatScrollLayout?
    @State private var isScrollingToLatest = false
    @State private var seekingLatest: ChatMessageScrollTarget?
    @State private var scrollViewID = UUID()
    @State private var variantScrollAnchor: (target: ChatMessageScrollTarget, rowOffset: CGFloat)?
    @State private var responseScrollTarget: ChatMessageScrollTarget?
    @State private var hasMeasuredResponse = false
    @State private var responseLayoutID = UUID()
    @State private var sendAnimation = ChatSendAnimationCoordinator()
    @State private var composerHeight: CGFloat = 44
    @State private var composerFrame: CGRect?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.chatSendAnimationEnabled) private var sendAnimationEnabled
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let presentedDeletion = deletion.flatMap { $0.matches(model) ? $0 : nil }
        let rows = model.messages.map(ChatMessageRowSnapshot.init)
        let selectionAnimation: Animation = reduceMotion ? .easeOut(duration: 0.15) : .smooth(duration: 0.27)
        GeometryReader { geometry in
            TimelineView(.animation(paused: presentedDeletion == nil)) { tick in
                let progress = presentedDeletion?.progress(at: tick.date) ?? 0
                let viewportShift = autoScrollState.isFollowing ? presentedDeletion?.viewportShift(to: geometry.size.height, at: tick.date) ?? 0 : 0
                chat(in: geometry, rows: rows, presentedDeletion: presentedDeletion, progress: progress, viewportShift: viewportShift)
                    .onChange(of: progress == 1, initial: true) { _, finished in
                        if finished, let presentedDeletion { finishDeletion(presentedDeletion.id) }
                    }
            }
        }
        .background { ChatSendGeometryReader(onChange: sendAnimation.updateViewport) }
        .overlay {
            ChatSendAnimationOverlay(coordinator: sendAnimation)
                .environment(\.chatAppearance, model.appearance)
        }
        .coordinateSpace(name: ChatSendHistoryEffect.viewportSpace)
        .animation(deletion == nil ? selectionAnimation : nil, value: bindings.selectedMessageIDs != nil)
        .onChange(of: presentedDeletion?.id) { _, id in
            if id != nil {
                sendAnimation.cancel()
                variantScrollAnchor = nil
                responseScrollTarget = nil
            } else if let deletion {
                finishDeletion(deletion.id)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                sendAnimation.cancel()
                if let deletion { finishDeletion(deletion.id) }
            }
        }
        .onChange(of: reduceMotion) { _, _ in sendAnimation.cancel() }
        .onChange(of: dynamicTypeSize) { _, _ in sendAnimation.cancel() }
        .onChange(of: sendAnimationEnabled) { _, _ in sendAnimation.cancel() }
        .onChange(of: bindings.selectedMessageIDs != nil) { _, isSelecting in
            if isSelecting { sendAnimation.cancel() }
        }
        .onDisappear {
            sendAnimation.cancel()
        }
        .sensoryFeedback(.impact(weight: .light, intensity: 0.45), trigger: model.completedResponseCount)
    }

    private func chat(in geometry: GeometryProxy, rows: [ChatMessageRowSnapshot],
                      presentedDeletion: ChatMessageDeletion?, progress: CGFloat, viewportShift: CGFloat) -> some View {
        let composerVisibility: CGFloat = presentedDeletion?.wasSelecting == true ? progress : 1
        let composerInset = composerHeight + ChatScreenLayout.composerVerticalPadding * 2
        let animatesStreamGrowth = followsStreamingResponse && seekingLatest == nil && (scrollLayout?.bottomOffset ?? 0) > 0
        return VStack(spacing: 0) {
            ScrollView {
                ChatMessageStack(
                    rows: rows,
                    botName: model.botName,
                    availableWidth: messageWidth(in: geometry),
                    actions: actions.messages,
                    deleteMessages: deleteMessages,
                    deletion: presentedDeletion,
                    deletionProgress: progress,
                    deletionGeometry: deletionGeometry,
                    viewportShift: viewportShift,
                    selectedMessageIDs: bindings.selectedMessageIDs,
                    toggleSelection: model.composer.isGenerating ? nil : toggleSelection,
                    regenerate: regenerate,
                    switchVariant: switchVariant,
                    branch: model.branch,
                    openParentChat: actions.openParentChat,
                    sendAnimation: sendAnimation,
                    streamingClearance: animatesStreamGrowth && model.messages.last?.content.isEmpty == false
                        ? ChatScreenLayout.streamingClearance : 0,
                    seekingLatest: seekingLatest,
                    onLatestFrame: { target, frame in
                        guard target == seekingLatest, let composerFrame,
                              abs(frame.maxY - composerFrame.minY) <= 32 else { return }
                        seekingLatest = nil
                    },
                    measuringTarget: variantScrollAnchor?.target ?? responseScrollTarget,
                    onMeasuredTarget: responseDidLayout
                )
                .id(responseLayoutID)
                .environment(\.chatAppearance, model.appearance)
                .environment(\.isGenerating, model.composer.isGenerating)
                .environment(\.chatSendAnimation, sendAnimation)
                .padding(.top, geometry.safeAreaInsets.top + ChatScreenLayout.topContentSpacing)
                .padding(.bottom, ChatScreenLayout.bottomContentPadding)
                .coordinateSpace(name: ChatSendHistoryEffect.contentSpace)
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.frame(in: .named(ChatSendHistoryEffect.viewportSpace)).minY
                } action: { top in
                    sendAnimation.recordHistoryTop(top)
                }
            }
            .accessibilityIdentifier("chat.messages")
            .scrollPosition($scrollPosition)
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .defaultScrollAnchor(.bottom, for: .alignment)
            .defaultScrollAnchor(autoScrollState.isFollowing && !animatesStreamGrowth ? .bottom : .top, for: .sizeChanges)
            .scrollDismissesKeyboard(.interactively)
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            // Reserve space for the edge effect while keeping the editor outside the scroll view's focus hierarchy.
            .safeAreaBar(edge: .bottom, spacing: 0) {
                Color.clear
                    .frame(height: bindings.selectedMessageIDs == nil ? composerInset : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .onScrollGeometryChange(for: ChatScrollMetrics.self) { geometry in
                ChatScrollMetrics(geometry: geometry)
            } action: { previous, current in
                updateAutoScrollState(from: previous, to: current)
            }
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, top in
                scrollTop = top
            }
            .onScrollGeometryChange(for: ChatScrollLayout.self, of: ChatScrollLayout.init) { _, layout in
                scrollLayout = layout
            }
            .task(id: scrollLayout) {
                // Read the committed content and composer dimensions together. A newer
                // layout supersedes this correction before it can move the viewport.
                guard !Task.isCancelled, let scrollLayout else { return }
                refreshScrollAfterLayout(scrollLayout)
            }
            .onScrollPhaseChange { _, newPhase in
                scrollPhase = newPhase
                if newPhase == .tracking || newPhase == .interacting {
                    seekingLatest = nil
                    variantScrollAnchor = nil
                    responseScrollTarget = nil
                    sendAnimation.cancel()
                    if let presentedDeletion { finishDeletion(presentedDeletion.id) }
                }
            }
            .onChange(of: responseScrollTarget) { _, target in
                guard let target else { return }
                // Bring a lazy replacement into view, then finish using its measured layout.
                scheduleResponseScroll(target)
            }
            .onChange(of: rows.last?.id) { _, target in
                if seekingLatest != target { seekingLatest = nil }
            }
            .onChange(of: model.historyID) { oldID, _ in
                // Persisting the first send creates a history ID in this same screen.
                guard oldID != nil || !model.messages.contains(where: sendAnimation.hides) else { return }
                sendAnimation.cancel()
                variantScrollAnchor = nil
                responseScrollTarget = nil
                seekingLatest = nil
                autoScrollState.resumeFollowing()
                // Rows arrive after the first layout. Keep the actual final row anchored
                // as the lazy stack measures the restored messages.
                alignToLatest()
            }
            .id(scrollViewID)
            .overlay(alignment: .topLeading) {
                if let presentedDeletion {
                    ChatMessageDeletionOverlay(deletion: presentedDeletion, progress: progress,
                                               viewportShift: viewportShift,
                                               availableWidth: messageWidth(in: geometry),
                                               botName: model.botName, reduceMotion: reduceMotion)
                        .environment(\.chatAppearance, model.appearance)
                }
            }
            .overlay(alignment: .bottom) {
                ZStack {
                    if autoScrollState.showsScrollToBottom {
                        ChatScrollToBottomButton(action: scrollToLatest)
                            .padding(.bottom, scrollButtonBottomPadding(in: geometry))
                            .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.9)))
                    }
                }
                .animation(.easeOut(duration: 0.18), value: autoScrollState.showsScrollToBottom)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { deletionGeometry.viewportHeight = $0 }
        .overlay(alignment: .bottom) {
            if bindings.selectedMessageIDs == nil {
                composerDock
                    .opacity(composerVisibility)
                    .offset(y: reduceMotion ? 0 : (1 - composerVisibility) * 12)
                    .onGeometryChange(for: CGRect.self) {
                        $0.frame(in: .named(ChatSendHistoryEffect.viewportSpace))
                    } action: { composerFrame = $0 }
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 12)))
            }
        }
    }

    private var composerDock: some View {
        ChatComposerDock(
            composer: model.composer,
            bindings: bindings,
            actions: actions.composer,
            send: send,
            hidesDepartingText: sendAnimation.hidesComposerText,
            measuredHeight: composerHeight,
            onMeasuredHeightChange: { height in
                if abs(composerHeight - height) > 0.5 { composerHeight = height }
            }
        )
    }

    private func toggleSelection(_ id: UUID) {
        guard !model.composer.isGenerating else { return }
        var selected = bindings.selectedMessageIDs ?? []
        if !selected.insert(id).inserted { selected.remove(id) }
        bindings.selectedMessageIDs = selected
    }

    private func send(_ source: ChatSendSource?) {
        sendAnimation.prepare(source: source, existingMessageIDs: Set(model.messages.map(\.id)),
                              enabled: sendAnimationEnabled && !reduceMotion && autoScrollState.isFollowing && !isUserScrolling)
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) { actions.composer.send() }
        if !bindings.inputText.isEmpty { sendAnimation.cancel() }
    }

    private func regenerate(_ message: ChatMessageModel) {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        transaction.scrollContentOffsetAdjustmentBehavior = .disabled
        withTransaction(transaction) {
            let previousIndex = message.currentIndex
            actions.messages.regenerate(message)
            guard message.currentIndex != previousIndex else { return }
            variantScrollAnchor = nil
            if message.id == model.messages.last?.id {
                // The old answer may span many screens, while its replacement is
                // just a typing indicator. Pin only the bottom across that layout.
                responseScrollTarget = nil
                autoScrollState.resumeFollowing()
                responseLayoutID = UUID()
                scrollPosition.scrollTo(edge: .bottom)
            } else {
                autoScrollState.pauseFollowing()
                revealReplacedResponse(message.scrollTarget)
            }
        }
    }

    private func switchVariant(_ id: UUID, _ offset: Int, rowTop: CGFloat?) {
        guard let message = model.messages.first(where: { $0.id == id }) else { return }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        transaction.scrollContentOffsetAdjustmentBehavior = .disabled
        withTransaction(transaction) {
            let previousIndex = message.currentIndex
            actions.messages.switchVariant(id, offset)
            guard message.currentIndex != previousIndex else { return }
            responseScrollTarget = nil
            autoScrollState.pauseFollowing()
            // Reveal the answer's start if the reader was down at the end of a tall variant.
            variantScrollAnchor = nil
            if let rowTop, rowTop < scrollTop {
                revealReplacedResponse(message.scrollTarget)
            } else {
                if let rowTop {
                    variantScrollAnchor = (message.scrollTarget, rowTop - scrollTop)
                }
                scrollPosition.isPositionedByUser = true
            }
        }
    }

    private func revealReplacedResponse(_ target: ChatMessageScrollTarget) {
        // The old variant can be taller than the entire replacement conversation.
        // Discard its pinned position and cached height before measuring the new row.
        hasMeasuredResponse = false
        responseLayoutID = UUID()
        scrollPosition = ScrollPosition(idType: ChatMessageScrollTarget.self)
        responseScrollTarget = target
    }

    private func scrollToLatest() {
        variantScrollAnchor = nil
        responseScrollTarget = nil
        autoScrollState.resumeFollowing()
        if let latest = model.messages.last?.scrollTarget, deletionGeometry.rowFrames[latest] == nil {
            // A distant, unmeasured row has only an estimated position. Start
            // the lazy layout from its bottom edge, as when reopening a chat.
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                seekingLatest = latest
                scrollViewID = UUID()
                scrollPosition = ScrollPosition(idType: ChatMessageScrollTarget.self, edge: .bottom)
            }
            return
        }
        isScrollingToLatest = true
        withAnimation(reduceMotion ? nil : .smooth(duration: ChatScreenLayout.scrollAnimationDuration), completionCriteria: .removed) {
            alignToLatest()
        } completion: {
            isScrollingToLatest = false
        }
    }

    private func alignToLatest() {
        if let target = model.messages.last?.scrollTarget {
            scrollPosition.scrollTo(id: target, anchor: .bottom)
        } else {
            scrollPosition.scrollTo(edge: .bottom)
        }
    }

    private func responseDidLayout(_ target: ChatMessageScrollTarget, _ top: CGFloat) {
        if responseScrollTarget == target {
            scheduleResponseScroll(target, measuredTop: top)
            return
        }
        // The lazy stack can adjust its estimates as the replacement row shrinks.
        // Use its committed position to restore the original reading position once.
        DispatchQueue.main.async {
            guard let anchor = variantScrollAnchor, anchor.target == target else { return }
            variantScrollAnchor = nil
            let destination = top - anchor.rowOffset
            guard abs(scrollTop - destination) > 1 else { return }
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                scrollPosition.scrollTo(x: 0, y: destination)
            }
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
                    scrollPosition.scrollTo(x: 0, y: measuredTop)
                } else {
                    scrollPosition.scrollTo(id: target, anchor: .top)
                }
            }
        }
    }

    private var followsStreamingResponse: Bool {
        autoScrollState.isFollowing && model.composer.isGenerating && model.messages.last?.isStreaming == true
    }

    private func refreshScrollAfterLayout(_ layout: ChatScrollLayout) {
        // When jumping over unmeasured lazy rows, let the explicit row target
        // finish. A point computed en route can land in the middle of history.
        guard !isUserScrolling, !isScrollingToLatest, seekingLatest == nil else { return }
        if let responseScrollTarget {
            if !hasMeasuredResponse {
                scrollPosition.scrollTo(id: responseScrollTarget, anchor: .top)
            }
        } else if followsStreamingResponse {
            guard layout.bottomOffset > 0, let target = model.messages.last?.scrollTarget,
                  let row = deletionGeometry.rowFrames[target], let composerFrame else {
                alignToLatest()
                return
            }
            // Lazy content height can be off by thousands of points after a long
            // jump. Follow the measured trailing edge relative to the composer.
            let distance = row.maxY + ChatScreenLayout.bottomContentPadding - composerFrame.minY
            guard abs(distance) > 1 else { return }
            let animation: Animation? = !reduceMotion && distance > 0 ? .smooth(duration: 0.22) : nil
            withAnimation(animation) {
                scrollPosition.scrollTo(x: 0, y: max(0, scrollTop + distance))
            }
        } else if autoScrollState.isFollowing {
            alignToLatest()
        }
    }

    private func messageWidth(in geometry: GeometryProxy) -> CGFloat {
        max(1, geometry.size.width - ChatScreenLayout.horizontalInset * 2)
    }

    private func scrollButtonBottomPadding(in geometry: GeometryProxy) -> CGFloat {
        guard bindings.selectedMessageIDs == nil else { return 8 }
        let frame = geometry.frame(in: .named(ChatSendHistoryEffect.viewportSpace))
        return max(8, frame.maxY - (composerFrame?.minY ?? frame.maxY) + 8)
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
    let deleteMessages: (Set<UUID>) -> Void
    let deletion: ChatMessageDeletion?
    let deletionProgress: CGFloat
    let deletionGeometry: ChatDeletionGeometry
    let viewportShift: CGFloat
    let selectedMessageIDs: Set<UUID>?
    let toggleSelection: ((UUID) -> Void)?
    let regenerate: (ChatMessageModel) -> Void
    let switchVariant: (UUID, Int, CGFloat?) -> Void
    let branch: ChatBranchMarker?
    let openParentChat: () -> Void
    let sendAnimation: ChatSendAnimationCoordinator
    let streamingClearance: CGFloat
    let seekingLatest: ChatMessageScrollTarget?
    let onLatestFrame: (ChatMessageScrollTarget, CGRect) -> Void
    let measuringTarget: ChatMessageScrollTarget?
    let onMeasuredTarget: (ChatMessageScrollTarget, CGFloat) -> Void
    @State private var variantRowTops: [ChatMessageScrollTarget: CGFloat] = [:]

    var body: some View {
        let historyStartY = sendAnimation.historyStartY
        LazyVStack(alignment: .leading, spacing: ChatScreenLayout.messageSpacing) {
            if let branch, !rows.contains(where: { $0.message.id == branch.afterMessageID }) {
                // Older branches have no persisted fork point. Keep their origin accessible.
                ChatBranchUI(date: branch.date, action: openParentChat)
                    .disabled(selectedMessageIDs != nil)
                    .modifier(ChatSendHistoryEffect(startY: historyStartY))
                    .padding(.horizontal, ChatScreenLayout.horizontalInset)
            }
            ForEach(rows) { row in
                let rowID = row.id
                let isNew = sendAnimation.isNewHistoryRow(row.message.id)
                let hasVariants = row.message.variantCount > 1
                // Keep one lazy item per message when deleting the branch point moves its divider.
                VStack(alignment: .leading, spacing: ChatScreenLayout.messageSpacing) {
                    MessageRow(
                        msg: row.message,
                        availableWidth: availableWidth,
                        botName: botName,
                        regenerate: regenerate,
                        switchVariant: { id, offset in switchVariant(id, offset, variantRowTops[rowID]) },
                        onEdit: actions.edit,
                        onDelete: { deleteMessages([$0]) },
                        onBranch: actions.branch,
                        isSelected: selectedMessageIDs?.contains(row.message.id),
                        onSelect: toggleSelection
                    )
                    // The outgoing bubble needs its final coordinates, and the new
                    // typing indicator fades in at its final position as history moves.
                    .modifier(ChatSendHistoryEffect(startY: isNew ? nil : historyStartY))
                    .opacity(isNew && !row.message.isUser ? 0 : 1)
                    .onGeometryChange(for: CGFloat?.self) { geometry in
                        guard hasVariants || measuringTarget == rowID, geometry.size.height > 0 else { return nil }
                        return geometry.frame(in: .named(ChatSendHistoryEffect.contentSpace)).minY.rounded()
                    } action: { top in
                        if hasVariants { variantRowTops[rowID] = top }
                        if measuringTarget == rowID, let top { onMeasuredTarget(rowID, top) }
                    }
                    .onDisappear {
                        if hasVariants { variantRowTops.removeValue(forKey: rowID) }
                    }

                    if let branch, row.message.id == branch.afterMessageID {
                        ChatBranchUI(date: branch.date, action: openParentChat)
                            .disabled(selectedMessageIDs != nil)
                            .modifier(ChatSendHistoryEffect(startY: historyStartY))
                    }
                }
                // The scroll target spans the viewport. An inset target can pull the whole
                // scroll view sideways when SwiftUI aligns it during a programmatic scroll.
                .padding(.horizontal, ChatScreenLayout.horizontalInset)
                .padding(.bottom, rowID == rows.last?.id ? streamingClearance : 0)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(ChatSendHistoryEffect.viewportSpace)) } action: {
                    deletionGeometry.rowFrames[rowID] = $0
                    if rowID == seekingLatest { onLatestFrame(rowID, $0) }
                }
                .onDisappear { deletionGeometry.rowFrames.removeValue(forKey: rowID) }
                .modifier(ChatMessageDeletionEffect(startFrame: deletion?.rowFrames[rowID]?.offsetBy(dx: 0, dy: viewportShift),
                                                    progress: deletionProgress))
                .id(rowID)
            }
        }
        .scrollTargetLayout()
        // Keep lazy layout changes from changing the scroll content's horizontal extent.
        .frame(width: availableWidth + ChatScreenLayout.horizontalInset * 2, alignment: .leading)
    }
}

private struct ChatComposerDock: View {
    let composer: ChatScreenModel.Composer
    let bindings: ChatScreenBindings
    let actions: ChatScreenActions.Composer
    let send: (ChatSendSource?) -> Void
    let hidesDepartingText: Bool
    let measuredHeight: CGFloat
    let onMeasuredHeightChange: (CGFloat) -> Void

    var body: some View {
        ChatInputBarHost(
            inputBar: ChatInputBar(
                inputText: bindings.$inputText,
                isGenerating: composer.isGenerating,
                isThinking: composer.isThinking,
                sendButtonStyle: composer.sendButtonStyle,
                placeholder: composer.placeholder,
                onSend: send,
                onStop: actions.stop,
                onGenerateResponse: actions.generateResponse,
                onMeasuredHeightChange: onMeasuredHeightChange,
                hidesDepartingText: hidesDepartingText
            )
        )
        .frame(height: measuredHeight)
        .padding(.vertical, ChatScreenLayout.composerVerticalPadding)
    }
}

private enum ChatScreenLayout {
    static let horizontalInset: CGFloat = 8
    static let messageSpacing: CGFloat = 12
    static let topContentSpacing: CGFloat = 12
    static let bottomContentPadding: CGFloat = 8
    static let streamingClearance: CGFloat = 14
    static let composerVerticalPadding: CGFloat = 8
    static let bottomStickinessThreshold: CGFloat = 24
    static let scrollAnimationDuration: TimeInterval = 0.32
}
