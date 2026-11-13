import Foundation

struct ChatBranchMarker {
    let date: Date
    let afterMessageID: UUID?

    init?(history: ChatHistory?) {
        guard let history, history.parentHistoryID != nil else { return nil }
        date = history.branchedAt ?? history.date
        afterMessageID = history.branchPointMessageID
    }
}
