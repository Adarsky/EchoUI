import SwiftUI

enum ThinkingStatus {
    private static let phrases = [
        "Connecting the dots",
        "Untangling a thought",
        "Trying another angle",
        "Letting the idea simmer",
        "Following a hunch"
    ]

    static func phrase(after elapsed: TimeInterval) -> String? {
        guard elapsed >= 7 else { return nil }
        let index = Int((elapsed - 7) / 5) % phrases.count
        return phrases[index]
    }
}

struct ThinkingStatusTimeline<Content: View>: View {
    let startedAt: Date?
    @ViewBuilder let content: (String?) -> Content

    var body: some View {
        if let startedAt {
            TimelineView(.periodic(from: startedAt, by: 1)) { context in
                content(ThinkingStatus.phrase(after: context.date.timeIntervalSince(startedAt)))
            }
        } else {
            content(nil)
        }
    }
}
