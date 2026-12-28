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
    @State private var streamMotion = ChatStreamMotion()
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
    @State private var highlightedID: UUID?
    @State private var lastJump: UUID?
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
        .task(id: model.jump) {
            guard let jump = model.jump, lastJump != jump.id,
                  let message = model.messages.first(where: { $0.id == jump.messageID }) else { return }
            await Task.yield()
            guard !Task.isCancelled else { return }
            lastJump = jump.id
            highlightedID = jump.messageID
            autoScrollState.pauseFollowing()
            // Hold the row itself while lazy layout resolves photo and text heights.
            // An absolute offset measured in the first frame can point at a later message.
            variantScrollAnchor = nil
            responseScrollTarget = nil
            seekingLatest = nil
            scrollPosition.scrollTo(id: message.scrollTarget, anchor: .center)
            try? await Task.sleep(for: .seconds(2))
            if lastJump == jump.id {
                withAnimation(reduceMotion ? nil : .easeOut) { highlightedID = nil }
            }
        }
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
                streamMotion.cancel()
                if let deletion { finishDeletion(deletion.id) }
            }
        }
        .onChange(of: reduceMotion) { _, _ in
            sendAnimation.cancel()
            streamMotion.cancel()
        }
        .onChange(of: dynamicTypeSize) { _, _ in sendAnimation.cancel() }
        .onChange(of: sendAnimationEnabled) { _, _ in sendAnimation.cancel() }
        .onChange(of: bindings.selectedMessageIDs != nil) { _, isSelecting in
            if isSelecting { sendAnimation.cancel() }
        }
        .onDisappear {
            sendAnimation.cancel()
            streamMotion.cancel()
        }
        .sensoryFeedback(.impact(weight: .light, intensity: 0.45), trigger: model.completedResponseCount)
    }

    private func chat(in geometry: GeometryProxy, rows: [ChatMessageRowSnapshot],
                      presentedDeletion: ChatMessageDeletion?, progress: CGFloat, viewportShift: CGFloat) -> some View {
        let composerVisibility: CGFloat = presentedDeletion?.wasSelecting == true ? progress : 1
        let composerInset = composerHeight + ChatScreenLayout.composerVerticalPadding * 2
        // A tall attachment strip can otherwise push its own editor under the
        // landscape keyboard. Keep the existing insets for text-only drafts.
        let historyInset = model.composer.attachments?.hasTray == true
            ? min(composerInset, max(0, geometry.size.height - geometry.safeAreaInsets.top))
            : composerInset
        let latestRowTolerance = followsStreamingResponse ? geometry.size.height / 2 : 32
        let pinsBottom = autoScrollState.isFollowing && (!followsStreamingResponse || seekingLatest != nil || isScrollingToLatest)
        let animatesStreamGrowth = followsStreamingResponse && !reduceMotion && !isUserScrolling
            && !isScrollingToLatest && seekingLatest == nil && scenePhase == .active
        return VStack(spacing: 0) {
            ScrollView {
                ChatMessageStack(
                    rows: rows,
                    highlightedID: highlightedID,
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
                    streamMotion: animatesStreamGrowth ? streamMotion : nil,
                    seekingLatest: seekingLatest,
                    onLatestFrame: { target, frame in
                        guard target == seekingLatest, let composerFrame,
                              abs(frame.maxY - composerFrame.minY) <= latestRowTolerance else { return }
                        // The first lazy estimate can include the composer's inset twice.
                        // Release that position before correcting the visible trailing edge.
                        if followsStreamingResponse {
                            scrollPosition.isPositionedByUser = true
                            DispatchQueue.main.async {
                                guard seekingLatest == target else { return }
                                seekingLatest = nil
                                guard model.messages.last?.scrollTarget == target,
                                      followsStreamingResponse, !isUserScrolling else { return }
                                alignStreamingTail(afterJump: true)
                            }
                        } else {
                            seekingLatest = nil
                        }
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
                .background {
                    ChatScrollMarker(motion: streamMotion, followsStream: followsStreamingResponse) {
                        scrollPosition = ScrollPosition(idType: ChatMessageScrollTarget.self)
                    }
                }
                .coordinateSpace(name: ChatSendHistoryEffect.contentSpace)
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.frame(in: .named(ChatSendHistoryEffect.viewportSpace)).minY
                } action: { top in
                    sendAnimation.recordHistoryTop(top)
                }
            }
            .accessibilityIdentifier("chat.messages")
            .scrollPosition($scrollPosition)
            .defaultScrollAnchor(model.jump == nil ? .bottom : .top, for: .initialOffset)
            .defaultScrollAnchor(.bottom, for: .alignment)
            .defaultScrollAnchor(pinsBottom ? .bottom : .top, for: .sizeChanges)
            .scrollDismissesKeyboard(.interactively)
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            // Reserve space for the edge effect while keeping the editor outside the scroll view's focus hierarchy.
            .safeAreaBar(edge: .bottom, spacing: 0) {
                Color.clear
                    .frame(height: bindings.selectedMessageIDs == nil ? historyInset : 0)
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
            .transaction { transaction in
                // Keep the line being read in place as the keyboard or attachment
                // tray changes the space below it. Leave scrolling and live follow alone.
                if !autoScrollState.isFollowing && scrollPhase == .idle {
                    transaction.scrollContentOffsetAdjustmentBehavior = .disabled
                }
            }
            .modifier(ChatScrollLayoutObserver(onLayout: refreshScrollAfterLayout))
            .onScrollPhaseChange { previousPhase, newPhase in
                scrollPhase = newPhase
                if newPhase == .tracking {
                    if followsStreamingResponse { scrollPosition.isPositionedByUser = true }
                    streamMotion.holdPosition()
                } else if newPhase == .interacting {
                    if streamMotion.releasePosition(bottomThreshold: ChatScreenLayout.bottomStickinessThreshold) {
                        scrollPosition.isPositionedByUser = true
                        autoScrollState.pauseFollowing()
                    }
                } else if previousPhase == .tracking, newPhase == .idle {
                    // A tap can briefly suspend layout corrections without starting a drag.
                    let held = streamMotion.releasePosition(bottomThreshold: ChatScreenLayout.bottomStickinessThreshold)
                    if followsStreamingResponse {
                        alignStreamingTail()
                    } else if held && autoScrollState.isFollowing {
                        withAnimation(reduceMotion ? nil : .smooth(duration: ChatScreenLayout.scrollAnimationDuration)) {
                            alignToLatest()
                        }
                    }
                }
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
                streamMotion.cancel()
                if seekingLatest != target { seekingLatest = nil }
            }
            .onChange(of: model.historyID) { oldID, _ in
                // Persisting the first send creates a history ID in this same screen.
                guard model.jump == nil else { return }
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
            .overlay {
                if rows.isEmpty && presentedDeletion == nil {
                    EmptyStoryHint()
                        .padding(.bottom, composerInset)
                        .allowsHitTesting(false)
                }
            }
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
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                seekingLatest = latest
                if model.jump != nil {
                    // A bookmark starts from a known row. Keep its lazy stack
                    // and retarget it instead of resetting to an estimated edge.
                    scrollPosition.scrollTo(id: latest, anchor: .bottom)
                } else {
                    scrollViewID = UUID()
                    scrollPosition = ScrollPosition(idType: ChatMessageScrollTarget.self, edge: .bottom)
                }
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
        guard !isUserScrolling, !streamMotion.isTracking, !streamMotion.hasCapturedTouch,
              !isScrollingToLatest, seekingLatest == nil else { return }
        if let responseScrollTarget {
            if !hasMeasuredResponse {
                scrollPosition.scrollTo(id: responseScrollTarget, anchor: .top)
            }
        } else if followsStreamingResponse {
            guard layout.bottomOffset > 0 else { return }
            alignStreamingTail()
        } else if autoScrollState.isFollowing {
            // A lazy stack can revise its measured heights while the keyboard
            // changes the viewport. Keep the edge, not a stale estimate of the last row.
            scrollPosition.scrollTo(edge: .bottom)
        }
    }

    private func alignStreamingTail(afterJump: Bool = false) {
        guard !streamMotion.isTracking, !streamMotion.hasCapturedTouch else { return }
        guard let target = model.messages.last?.scrollTarget,
              let row = deletionGeometry.rowFrames[target], let composerFrame else {
            alignToLatest()
            return
        }
        // A lazy stack can only estimate the heights of unmeasured rows.
        // Align the actual trailing edge and animate its displacement separately.
        let distance = row.maxY + ChatScreenLayout.bottomContentPadding - composerFrame.minY
        guard abs(distance) > 1 else { return }
        if !afterJump || !streamMotion.moveViewport(by: distance) {
            scrollPosition.scrollTo(x: 0, y: max(0, scrollTop + distance))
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
            isUserScrolling: scrollPhase == .interacting || scrollPhase == .decelerating,
            bottomThreshold: ChatScreenLayout.bottomStickinessThreshold
        )
    }
}

/// Keep content-size updates local so each new line doesn't rebuild the conversation.
private struct ChatScrollLayoutObserver: ViewModifier {
    let onLayout: (ChatScrollLayout) -> Void
    @State private var layout: ChatScrollLayout?

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: ChatScrollLayout.self, of: ChatScrollLayout.init) { _, current in
                layout = current
            }
            .task(id: layout) {
                // Read the committed content and composer dimensions together. A newer
                // layout supersedes this correction before it can move the viewport.
                guard !Task.isCancelled, let layout else { return }
                onLayout(layout)
            }
    }
}

private struct ChatMessageStack: View {
    let rows: [ChatMessageRowSnapshot]
    let highlightedID: UUID?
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
    let streamMotion: ChatStreamMotion?
    let seekingLatest: ChatMessageScrollTarget?
    let onLatestFrame: (ChatMessageScrollTarget, CGRect) -> Void
    let measuringTarget: ChatMessageScrollTarget?
    let onMeasuredTarget: (ChatMessageScrollTarget, CGFloat) -> Void
    @State private var variantRowTops: [ChatMessageScrollTarget: CGFloat] = [:]

    var body: some View {
        Group {
            if rows.count <= 12 {
                // In a short thread a single multi-screen answer can dominate
                // the lazy height estimate and put the next reply off screen.
                VStack(alignment: .leading, spacing: ChatScreenLayout.messageSpacing) { messages }
            } else {
                LazyVStack(alignment: .leading, spacing: ChatScreenLayout.messageSpacing) { messages }
            }
        }
        .scrollTargetLayout()
        .frame(width: availableWidth + ChatScreenLayout.horizontalInset * 2, alignment: .leading)
    }

    @ViewBuilder private var messages: some View {
        let historyStartY = sendAnimation.historyStartY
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
                    onBookmark: actions.bookmark,
                    isBookmarked: actions.isBookmarked,
                    isSelected: selectedMessageIDs?.contains(row.message.id),
                    onSelect: toggleSelection
                )
                .background {
                    if highlightedID == row.message.id {
                        RoundedRectangle(cornerRadius: 16).fill(Color.accentColor.opacity(0.17))
                    }
                }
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
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(ChatSendHistoryEffect.viewportSpace)) } action: { frame in
                let previous = deletionGeometry.rowFrames.updateValue(frame, forKey: rowID)
                if rowID == seekingLatest { onLatestFrame(rowID, frame) }
                // The lazy stack may revise its estimated origin without moving
                // the visible lines. Ease only the actual displacement of the reply.
                if let streamMotion, rowID == rows.last?.id, !row.message.content.isEmpty,
                   let previous, previous.width == frame.width {
                    streamMotion.compensate(frame.minY - previous.minY)
                }
            }
            .onDisappear { deletionGeometry.rowFrames.removeValue(forKey: rowID) }
            .modifier(ChatMessageDeletionEffect(startFrame: deletion?.rowFrames[rowID]?.offsetBy(dx: 0, dy: viewportShift),
                                                progress: deletionProgress))
            .id(rowID)
        }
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
                placeholder: composer.placeholder,
                attachments: composer.attachments,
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
    static let bottomContentPadding: CGFloat = 6
    static let composerVerticalPadding: CGFloat = 8
    static let bottomStickinessThreshold: CGFloat = 24
    static let scrollAnimationDuration: TimeInterval = 0.32
}
