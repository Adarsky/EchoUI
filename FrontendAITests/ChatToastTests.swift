import Foundation
import Testing
@testable import FrontendAI

@MainActor
struct ChatToastTests {
    @Test func aLateDismissalOnlyRemovesTheIntendedEvent() {
        let stack = ChatToasts()
        let first = ChatNotification.copied
        let second = ChatNotification.copied
        stack.show(first)
        stack.show(second)
        #expect(stack.items == [second, first])
        stack.dismiss(first.id)
        stack.dismiss(first.id)
        #expect(stack.items == [second])
        stack.clear()
        #expect(stack.items.isEmpty)
    }

    @Test func aBurstKeepsTheLastThreeConfirmationsAndTheUnreadError() {
        let stack = ChatToasts()
        let issue = ChatNotification.error("Save failed", message: "Please retry.")
        let repeated = ChatNotification.error(issue.title, message: issue.message!)
        stack.show(issue)
        stack.show(repeated)
        let events: [ChatNotification] = [.copied, .branched, .copied, .newChat]
        for event in events { stack.show(event) }
        #expect(stack.items == [events[3], events[2], events[1], repeated])
        stack.dismissConfirmations()
        #expect(stack.items == [repeated])
        let sheet = ChatToasts()
        sheet.show(.copied)
        #expect(stack.items == [repeated])
    }

    @Test func aPickerOnlyOpensOnceAfterThePopoverCloses() {
        let draft = ChatAttachmentDraft()
        draft.configure(for: nil, support: .init(photos: true, pdf: true))
        draft.showsMenu = true
        draft.choose(.photos)
        #expect(!draft.showsMenu && !draft.showsPhotos)
        draft.choose(.files)
        draft.menuDidDisappear()
        #expect(draft.showsPhotos && !draft.showsFiles)
        draft.showsPhotos = false
        draft.menuDidDisappear()
        #expect(!draft.showsPhotos && !draft.showsFiles)

        draft.showsMenu = true
        draft.choose(.files)
        draft.clear()
        draft.menuDidDisappear()
        #expect(!draft.showsFiles)
    }

    @Test func changingModelsClosesTheMenuWithoutOpeningAPicker() {
        let draft = ChatAttachmentDraft()
        let images = AttachmentSupport(photos: true, pdf: false)
        draft.configure(for: nil, support: images)
        #expect(draft.canAttach)
        draft.showsMenu = true
        draft.configure(for: nil, support: images)
        #expect(draft.showsMenu)
        draft.configure(for: nil, support: .none)
        #expect(!draft.canAttach && !draft.showsMenu)
        #expect(!draft.showsPhotos && !draft.showsCamera && !draft.showsFiles)
        #expect(draft.error == nil)

        draft.configure(for: nil, support: images)
        draft.showsMenu = true
        draft.choose(.photos)
        draft.configure(for: nil, support: .init(photos: true, pdf: true))
        draft.menuDidDisappear()
        #expect(!draft.showsPhotos)
    }
}
