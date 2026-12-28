import XCTest

extension XCTestCase {
    @MainActor
    func confirmPhotoSelection(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let add = app.buttons.matching(NSPredicate(
            format: "(label BEGINSWITH 'Add' OR label BEGINSWITH 'Добав' OR label IN {'Done', 'Готово'}) AND identifier != 'chat.attach'"
        )).firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 4), app.debugDescription, file: file, line: line)
        add.tap()
    }

    @MainActor
    func selectPhoto(at index: Int, in app: XCUIApplication) {
        // The system grid's image identifier is the same in every picker language.
        let photos = app.images.matching(identifier: "PXGGridLayout-Info")
        XCTAssertTrue(photos.element(boundBy: 1).waitForExistence(timeout: 10), "Expected two sample photos in the simulator picker.")
        // The remote Photos service can report every thumbnail as non-hittable while
        // the grid is onscreen. In landscape the privacy notice can push the
        // first row's centers behind the toolbar. Tap the visible part instead.
        let screen = app.frame
        let viewport = screen.insetBy(dx: 0, dy: screen.width > screen.height ? 70 : 100)
        let visible = photos.allElementsBoundByIndex.map { $0.frame.intersection(viewport) }
            .filter { $0.width > 0 && $0.height >= 24 }
        guard visible.count > index else {
            XCTFail("The simulator picker has too few visible sample photos.")
            return
        }
        // The oldest visible photos are the simulator's stock samples.
        let frame = visible[visible.count - 1 - index]
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX - screen.minX, dy: frame.midY - screen.minY))
            .tap()
    }
}
