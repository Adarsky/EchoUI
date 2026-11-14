import Foundation

extension PrivateChatVisibility {
    static func canAccess(botID: UUID, folders: [ChatFolder], isUnlocked: Bool) -> Bool {
        isUnlocked || !folders.contains { folder in
            folder.isPrivate && folder.botIDStrings.contains { UUID(uuidString: $0) == botID }
        }
    }

    static func visibleHistories(
        from histories: [ChatHistory], folders: [ChatFolder], isUnlocked: Bool
    ) -> [ChatHistory] {
        guard !isUnlocked else { return histories }
        // A deleted character can still have histories and a private folder membership.
        // Filter by the stored ID, not by the set of currently existing characters.
        let privateIDs = Set(folders.filter(\.isPrivate).flatMap(\.botIDStrings).compactMap(UUID.init(uuidString:)))
        return histories.filter { !privateIDs.contains($0.botID) }
    }
}
