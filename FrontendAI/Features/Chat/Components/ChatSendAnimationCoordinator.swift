import SwiftUI

@MainActor
@Observable
final class ChatSendAnimationCoordinator {
    private(set) var flight: ChatSendFlight?
    private(set) var viewport: ChatSendGeometry?
    private(set) var source: ChatSendSource?
    private(set) var hidesComposerText = false
    private(set) var historyStartY: CGFloat?
    @ObservationIgnored private var historyTop: CGFloat?
    private var existingMessageIDs: Set<UUID> = []
    private var requestID: UUID?
    @ObservationIgnored private var expiryTask: Task<Void, Never>?
    @ObservationIgnored private var flightDeadline: TimeInterval?

    // Telegram's default text-send timing; text and bubble bounds animate independently.
    // https://github.com/TelegramMessenger/Telegram-iOS/blob/master/submodules/TelegramUI/Sources/ChatMessageTransitionNode.swift
    static let duration = 0.3
    static let animation = Animation.timingCurve(0.1992, 0.0106, 0.2792, 0.9103, duration: duration)

    func updateViewport(_ geometry: ChatSendGeometry) {
        if let viewport, viewport.windowID != geometry.windowID
            || abs(viewport.frame.width - geometry.frame.width) > 1
            || abs(viewport.frame.minX - geometry.frame.minX) > 1
            || abs(viewport.frame.minY - geometry.frame.minY) > 1 {
            cancel()
        }
        viewport = geometry
    }

    func prepare(source: ChatSendSource?, existingMessageIDs: Set<UUID>, enabled: Bool) {
        cancel()
        guard enabled, let source, let viewport,
              source.geometry.isValid, source.geometry.windowID == viewport.windowID,
              viewport.frame.intersects(source.geometry.frame) else { return }
        self.source = source
        historyStartY = historyTop
        hidesComposerText = true
        self.existingMessageIDs = existingMessageIDs
        let id = UUID()
        requestID = id
        // Also releases the real row if layout or an animation completion is interrupted.
        expiryTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(700)) } catch { return }
            self?.finish(id)
        }
    }

    func recordHistoryTop(_ top: CGFloat) {
        historyTop = top.isFinite ? top : nil
    }

    func releaseHistory(_ id: UUID) {
        guard requestID == id else { return }
        historyStartY = nil
    }

    func isNewHistoryRow(_ id: UUID) -> Bool {
        historyStartY != nil && !existingMessageIDs.contains(id)
    }

    func hides(_ message: ChatMessageModel) -> Bool {
        flight?.message.id == message.id || matchesPendingSource(message)
    }

    func needsGeometry(for message: ChatMessageModel) -> Bool {
        message.sendAnimationPending || flight?.message.id == message.id
    }

    func measure(_ message: ChatMessageModel, at geometry: ChatSendGeometry) {
        if flight?.message.id == message.id {
            guard validDestination(geometry) else { cancel(); return }
            guard flight?.destination != geometry else { return }
            // Retarget the visual copy when keyboard/composer insets finish changing.
            let remaining = max(0, (flightDeadline ?? 0) - ProcessInfo.processInfo.systemUptime)
            withAnimation(.timingCurve(0.1992, 0.0106, 0.2792, 0.9103, duration: remaining)) {
                flight?.destination = geometry
            }
            return
        }
        guard message.sendAnimationPending else { return }
        guard matchesPendingSource(message), let source, let requestID else {
            _ = message.consumeSendAnimation()
            return
        }
        guard validDestination(geometry), !message.markdownBlocks.contains(where: Self.containsImage) else {
            _ = message.consumeSendAnimation()
            cancel()
            return
        }
        _ = message.consumeSendAnimation()
        flightDeadline = ProcessInfo.processInfo.systemUptime + Self.duration
        flight = ChatSendFlight(id: requestID, source: source, message: message, destination: geometry)
        self.source = nil
    }

    func finish(_ id: UUID) {
        guard requestID == id else { return }
        cancel()
    }

    func releaseComposer(_ id: UUID) {
        guard requestID == id else { return }
        hidesComposerText = false
    }

    func cancel() {
        expiryTask?.cancel()
        expiryTask = nil
        flightDeadline = nil
        requestID = nil
        source = nil
        historyStartY = nil
        hidesComposerText = false
        flight = nil
        existingMessageIDs = []
    }

    private func matchesPendingSource(_ message: ChatMessageModel) -> Bool {
        source?.text == message.content && message.isUser && message.sendAnimationPending
            && !existingMessageIDs.contains(message.id)
    }

    private func validDestination(_ geometry: ChatSendGeometry) -> Bool {
        guard let viewport, geometry.isValid, geometry.windowID == viewport.windowID else { return false }
        // Large or offscreen messages simply appear in their real layout. Never force a scroll.
        return geometry.frame.width <= viewport.frame.width
            && geometry.frame.height <= viewport.frame.height
            && viewport.frame.insetBy(dx: -1, dy: -1).contains(geometry.frame)
    }

    private static func containsImage(_ block: ChatMarkdownBlock) -> Bool {
        block.parts.contains { $0.imageURL != nil } || block.children.contains(where: containsImage)
    }
}

extension EnvironmentValues {
    @Entry var chatSendAnimation: ChatSendAnimationCoordinator? = nil
    @Entry var chatSendAnimationEnabled = true
}
