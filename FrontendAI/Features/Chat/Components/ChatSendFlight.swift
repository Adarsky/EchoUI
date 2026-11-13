import Foundation

struct ChatSendFlight: Identifiable {
    let id: UUID
    let source: ChatSendSource
    let message: ChatMessageModel
    var destination: ChatSendGeometry
}
