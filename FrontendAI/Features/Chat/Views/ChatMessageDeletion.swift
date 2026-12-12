import Foundation

/// Captures the visible history before the saved deletion changes its layout.
struct ChatMessageDeletion: Identifiable {
    struct Departure: Identifiable {
        let message: ChatMessageModel
        let frame: CGRect
        var id: UUID { message.id }
    }

    let id = UUID()
    let departures: [Departure]
    let rowFrames: [ChatMessageScrollTarget: CGRect]
    let viewportHeight: CGFloat
    let wasSelecting: Bool
    private let duration: TimeInterval
    private let confirmedAt = Date.now
    private let historyID: UUID?
    private let remainingIDs: [UUID]

    init(model: ChatScreenModel, removedIDs: Set<UUID>, geometry: ChatDeletionGeometry, wasSelecting: Bool, reduceMotion: Bool) {
        rowFrames = geometry.rowFrames
        viewportHeight = geometry.viewportHeight
        departures = model.messages.compactMap { message in
            guard removedIDs.contains(message.id), let frame = geometry.rowFrames[message.scrollTarget],
                  frame.maxY > 0, frame.minY < geometry.viewportHeight else { return nil }
            return Departure(message: message, frame: frame)
        }
        self.wasSelecting = wasSelecting
        duration = reduceMotion ? 0.2 : 0.65
        historyID = model.historyID
        remainingIDs = model.messages.map(\.id).filter { !removedIDs.contains($0) }
    }

    func progress(at date: Date) -> CGFloat {
        // Let the system return the lifted preview to its bubble before it dissolves.
        let elapsed = date.timeIntervalSince(confirmedAt) - (wasSelecting ? 0 : 0.25)
        let t = min(1, max(0, elapsed / duration))
        return t * t * (3 - 2 * t)
    }

    func viewportShift(to height: CGFloat, at date: Date) -> CGFloat {
        // The keyboard supplies its final inset before it finishes moving onscreen.
        let t = min(1, max(0, date.timeIntervalSince(confirmedAt) / 0.3))
        return (height - viewportHeight) * (1 - pow(1 - t, 3))
    }

    func matches(_ model: ChatScreenModel) -> Bool {
        // Saving an unsaved greeting for the first time can assign a history ID.
        (historyID == nil || historyID == model.historyID)
            && model.messages.lazy.map(\.id).elementsEqual(remainingIDs)
    }
}
