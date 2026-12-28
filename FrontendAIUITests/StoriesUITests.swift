import XCTest

@MainActor
final class StoriesUITests: XCTestCase {
    func testServerAddressesAndSections() {
        let app = launch("--servers")
        XCTAssertTrue(app.staticTexts["Self-hosted"].waitForExistence(timeout: 7), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Address: 192.0.2.12:13576"].exists)
        XCTAssertTrue(app.staticTexts["Address: openrouter.ai"].exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Thinking:'")).firstMatch.exists)
        capture("API Servers", in: app)
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["Other APIs"].exists)
        XCTAssertTrue(app.staticTexts["Address: gateway.example.com"].exists)
    }

    private func launch(_ flags: String...) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--stories-ui-testing"] + flags
        app.launch()
        return app
    }

    private func button(_ prefix: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
    }

    private func capture(_ name: String, in app: XCUIApplication) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    func testReplyContinuesOnHomeAndReattachesOnReturn() {
        let app = launch()
        let yuki = app.staticTexts["Yuki"].firstMatch
        XCTAssertTrue(yuki.waitForExistence(timeout: 8))
        yuki.tap()
        let input = app.descendants(matching: .any)["chat.input"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText("When is the last train?")
        app.buttons["Send message"].tap()
        let thinking = app.buttons["chat.thinking"]
        XCTAssertTrue(thinking.waitForExistence(timeout: 5))
        let dots = app.descendants(matching: .any)["chat.typing"].firstMatch
        XCTAssertTrue(dots.isHittable)
        XCTAssertLessThan(thinking.frame.maxY, dots.frame.minY)
        capture("Thinking", in: app)
        let back = app.navigationBars.buttons["BackButton"].firstMatch
        back.tap()
        let typing = app.descendants(matching: .any)["chat.list.typing"].firstMatch
        XCTAssertTrue(typing.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertGreaterThan(typing.frame.minY, yuki.frame.maxY)
        XCTAssertFalse(app.staticTexts["You: When is the last train?"].exists)
        capture("Generating", in: app)
        yuki.tap()
        XCTAssertTrue(app.buttons["Stop generating"].waitForExistence(timeout: 4))
        XCTAssertTrue(thinking.isHittable)
        back.tap()
        XCTAssertTrue(typing.waitForNonExistence(timeout: 16))
        XCTAssertTrue(app.staticTexts["Yuki: The night train leaves at eleven."].waitForExistence(timeout: 5))
        yuki.tap()
        let replies = app.scrollViews["chat.messages"].staticTexts.matching(NSPredicate(format: "label == 'The night train leaves at eleven.'"))
        XCTAssertTrue(replies.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(replies.count, 1)
        XCTAssertFalse(dots.exists)
        thinking.tap()
        XCTAssertTrue(app.staticTexts["chat.thinking.title"].waitForExistence(timeout: 5))
        capture("Reasoning", in: app)
    }

    func testFollowingBookmarksDoesNotInterruptAReply() {
        let app = launch("--several-moments", "--slow-reply")
        let mira = app.staticTexts["Mira"].firstMatch
        XCTAssertTrue(mira.waitForExistence(timeout: 7))
        mira.tap()
        let input = app.descendants(matching: .any)["chat.input"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText("What happens next?")
        app.buttons["Send message"].tap()
        let stop = app.buttons["Stop generating"]
        XCTAssertTrue(stop.waitForExistence(timeout: 5))

        func openBookmark(containing quote: String) {
            app.buttons["chat.header.profile"].tap()
            let bookmarks = app.buttons["character.bookmarks"]
            XCTAssertTrue(bookmarks.waitForExistence(timeout: 5))
            if bookmarks.value as? String != "Expanded" { bookmarks.tap() }
            let moment = app.buttons.matching(NSPredicate(
                format: "identifier BEGINSWITH 'moment.open.' AND label CONTAINS %@", quote
            )).firstMatch
            if !moment.waitForExistence(timeout: 1) || !moment.isHittable { app.swipeUp() }
            XCTAssertTrue(moment.wait(for: \.isHittable, toEqual: true, timeout: 5))
            moment.tap()
        }

        openBookmark(containing: "lighthouse flashes")
        XCTAssertTrue(app.staticTexts["If the lighthouse flashes twice, don’t answer."].wait(
            for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(stop.isHittable)
        openBookmark(containing: "lost compass")
        XCTAssertTrue(app.staticTexts["The lost compass points west."].waitForExistence(timeout: 5))
        XCTAssertFalse(stop.exists)
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        let typing = app.descendants(matching: .any)["chat.list.typing"].firstMatch
        XCTAssertTrue(typing.waitForExistence(timeout: 5))
        mira.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        stop.tap()
        XCTAssertTrue(stop.waitForNonExistence(timeout: 5))
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(mira.waitForExistence(timeout: 5))
        XCTAssertFalse(typing.exists)
    }

    func testDocumentsCanBeReadInChatAndStayOutOfPhotos() {
        let app = launch("--shared-documents")
        let bot = app.staticTexts["Yuki"].firstMatch
        XCTAssertTrue(bot.waitForExistence(timeout: 7))
        bot.tap()
        let notes = app.buttons.matching(NSPredicate(format: "label == 'View Travel notes.txt'")).firstMatch
        XCTAssertTrue(notes.waitForExistence(timeout: 7), app.debugDescription)
        capture("Document attachments", in: app)
        notes.tap()
        let text = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Meet at platform nine.'")).firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 6), app.debugDescription)
        app.swipeLeft()
        XCTAssertTrue(app.navigationBars["2 of 2"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Night train • Platform 9"].waitForExistence(timeout: 6), app.debugDescription)
        capture("PDF preview", in: app)
        app.buttons["media.close"].tap()
        app.buttons["chat.header.profile"].tap()
        XCTAssertTrue(app.buttons["character.bookmarks"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.staticTexts["Photos in This Chat"].exists)
    }

    func testPhotoStackStaysAboveCaptionAndTracksTheViewer() {
        let app = launch()
        let bot = app.staticTexts["Mira"].firstMatch
        XCTAssertTrue(bot.waitForExistence(timeout: 7))
        bot.tap()
        let stack = button("message.file.", in: app)
        func photo(_ position: Int) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'message.file.' AND value == %@",
                                             "\(position) of 2")).firstMatch
        }
        XCTAssertTrue(photo(1).waitForExistence(timeout: 7), app.debugDescription)
        let first = stack.identifier
        let caption = app.staticTexts["What do these symbols mean?"]
        XCTAssertTrue(caption.exists)
        let frame = stack.frame
        XCTAssertLessThan(frame.maxY + 10, caption.frame.minY)
        XCTAssertEqual(frame.maxX, caption.frame.maxX + 12, accuracy: 3)
        capture("Photo stack", in: app)

        stack.swipeLeft()
        XCTAssertTrue(photo(2).waitForExistence(timeout: 4), app.debugDescription)
        XCTAssertNotEqual(stack.identifier, first)
        XCTAssertFalse(app.buttons["media.close"].exists)
        XCTAssertEqual(frame.maxY, stack.frame.maxY, accuracy: 1)
        capture("Next card", in: app)
        stack.tap()
        XCTAssertTrue(app.navigationBars["2 of 2"].waitForExistence(timeout: 5))
        capture("Stack viewer", in: app)
        app.swipeRight()
        XCTAssertTrue(app.navigationBars["1 of 2"].waitForExistence(timeout: 5))
        app.buttons["media.close"].tap()
        XCTAssertTrue(photo(1).waitForExistence(timeout: 5))
        XCTAssertEqual(stack.identifier, first)
        stack.swipeRight()
        XCTAssertTrue(photo(2).waitForExistence(timeout: 4))
        stack.press(forDuration: 0.8)
        XCTAssertTrue(app.buttons["Bookmark"].waitForExistence(timeout: 4))
        app.buttons["Bookmark"].tap()
    }

    func testMixedPhotosCycleWithoutIncludingDocuments() {
        let app = launch("--mixed-photos", "--light-preview")
        let bot = app.staticTexts["Mira"].firstMatch
        XCTAssertTrue(bot.waitForExistence(timeout: 7))
        bot.tap()
        let stack = app.buttons.matching(NSPredicate(format: "label == 'View Photo'")).firstMatch
        let file = app.buttons["View Map.txt"]
        XCTAssertTrue(stack.waitForExistence(timeout: 6))
        XCTAssertTrue(file.exists)
        XCTAssertLessThan(stack.frame.maxY, file.frame.minY)
        let first = stack.identifier
        capture("Mixed photos", in: app)
        for expected in [2, 3, 1] {
            stack.swipeLeft()
            let front = app.buttons.matching(NSPredicate(format: "value == %@", "\(expected) of 3")).firstMatch
            XCTAssertTrue(front.waitForExistence(timeout: 3))
        }
        XCTAssertEqual(first, stack.identifier)
        stack.swipeRight()
        stack.tap()
        XCTAssertTrue(app.navigationBars["3 of 3"].waitForExistence(timeout: 5))
        app.buttons["media.close"].tap()
        file.tap()
        XCTAssertTrue(app.staticTexts["Walk north."].waitForExistence(timeout: 5))
        app.buttons["media.close"].tap()
        XCTAssertTrue(file.waitForExistence(timeout: 5))
    }

    func testDraggingVerticallyOnPhotosScrollsTheStory() {
        let app = launch("--long-story")
        let moment = button("moment.open.", in: app)
        XCTAssertTrue(moment.waitForExistence(timeout: 7))
        moment.tap()
        let stack = button("message.file.", in: app)
        XCTAssertTrue(stack.waitForExistence(timeout: 7))
        XCTAssertTrue(stack.wait(for: \.isHittable, toEqual: true, timeout: 5))
        let start = stack.frame.midY
        stack.swipeUp()
        XCTAssertTrue(!stack.exists || stack.frame.midY < start - 60)
        XCTAssertFalse(app.buttons["media.close"].exists)
    }

    private func openPhotoDraft(indices: [Int]) -> XCUIApplication {
        let app = launch()
        let yuki = app.staticTexts["Yuki"].firstMatch
        XCTAssertTrue(yuki.waitForExistence(timeout: 8))
        yuki.tap()
        let attach = app.buttons["chat.attach"]
        XCTAssertTrue(attach.waitForExistence(timeout: 6))
        attach.tap()
        XCTAssertTrue(app.buttons["Camera"].waitForExistence(timeout: 3))
        app.buttons["Photos"].tap()
        for index in indices { selectPhoto(at: index, in: app) }
        capture("Photo selection", in: app)
        confirmPhotoSelection(in: app)
        let last = app.buttons.matching(identifier: "chat.attachment.remove").element(boundBy: indices.count - 1)
        XCTAssertTrue(last.waitForExistence(timeout: 8), app.debugDescription)
        return app
    }

    private func waitForPhotoReply(in app: XCUIApplication) {
        // The text renderer can expose the same response as a TextView or StaticText.
        let reply = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'The photo came through.'")).firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 7), app.debugDescription)
    }

    func testDraftPhotosOpenAtTappedImageAndSwipeWithoutRemoving() {
        let app = openPhotoDraft(indices: [2, 1, 3, 0])
        let previews = app.buttons.matching(identifier: "chat.attachment.preview")
        let remove = app.buttons.matching(identifier: "chat.attachment.remove")
        let second = previews.element(boundBy: 1)
        XCTAssertTrue(second.wait(for: \.isHittable, toEqual: true, timeout: 4))
        XCTAssertEqual(previews.count, 4)
        XCTAssertEqual(second.value as? String, "2 of 4")
        XCTAssertEqual(remove.element(boundBy: 1).value as? String, "2 of 4")
        XCTAssertGreaterThanOrEqual(second.frame.width, 90)
        XCTAssertGreaterThanOrEqual(second.frame.height, 90)
        let cross = remove.element(boundBy: 1).frame
        XCTAssertGreaterThan(cross.minX, second.frame.midX)
        XCTAssertLessThan(cross.maxY, second.frame.midY)
        capture("Draft thumbnails", in: app)
        second.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.navigationBars["2 of 4"].waitForExistence(timeout: 4))
        capture("Draft photo preview", in: app)
        app.swipeLeft()
        XCTAssertTrue(app.navigationBars["3 of 4"].waitForExistence(timeout: 4))
        app.buttons["media.close"].tap()
        XCTAssertTrue(second.wait(for: \.isHittable, toEqual: true, timeout: 4))
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        XCTAssertEqual(remove.count, 4)
        second.swipeLeft()
        let last = previews.element(boundBy: 3)
        XCTAssertTrue(last.wait(for: \.isHittable, toEqual: true, timeout: 3))
        last.tap()
        XCTAssertTrue(app.navigationBars["4 of 4"].waitForExistence(timeout: 4))
        app.buttons["media.close"].tap()
        let lastCross = remove.element(boundBy: 3)
        XCTAssertTrue(lastCross.wait(for: \.isHittable, toEqual: true, timeout: 4))
        lastCross.tap()
        XCTAssertEqual(previews.count, 3)
        XCTAssertEqual(remove.count, 3)
        XCTAssertFalse(app.buttons["media.close"].exists)
    }

    func testFourPhotosStayTogetherAfterReopeningTheChat() {
        let app = openPhotoDraft(indices: [2, 1, 3, 0])
        let input = app.descendants(matching: .any)["chat.input"].firstMatch
        input.tap()
        input.typeText("Our next stop?")
        app.buttons["Send message"].tap()
        waitForPhotoReply(in: app)
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        app.staticTexts["Yuki"].firstMatch.tap()
        let stack = button("message.file.", in: app)
        XCTAssertTrue(stack.waitForExistence(timeout: 7))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == 'View Photo'")).count, 1)
        let caption = app.staticTexts["Our next stop?"]
        XCTAssertLessThan(stack.frame.maxY, caption.frame.minY)
        XCTAssertLessThan(caption.frame.width, stack.frame.width)
        capture("Four photos", in: app)
        for expected in [2, 3] {
            stack.swipeLeft(velocity: .slow)
            let front = app.buttons.matching(NSPredicate(format: "value == %@", "\(expected) of 4")).firstMatch
            XCTAssertTrue(front.waitForExistence(timeout: 3))
        }
        stack.tap()
        XCTAssertTrue(app.navigationBars["3 of 4"].waitForExistence(timeout: 4))
        app.swipeLeft()
        XCTAssertTrue(app.navigationBars["4 of 4"].waitForExistence(timeout: 4))
        app.buttons["media.close"].tap()
        XCTAssertTrue(stack.waitForExistence(timeout: 5))
        XCTAssertEqual(stack.value as? String, "4 of 4")
        stack.swipeLeft(velocity: .slow)
        XCTAssertEqual(stack.value as? String, "1 of 4")
    }

    func testPhotoOnlySendAndGallery() {
        let app = openPhotoDraft(indices: [0, 1])
        let remove = app.buttons.matching(identifier: "chat.attachment.remove")
        remove.firstMatch.tap()
        XCTAssertEqual(remove.count, 1)
        capture("Photo draft", in: app)
        app.buttons["Send message"].tap()
        waitForPhotoReply(in: app)
        XCTAssertFalse(remove.firstMatch.exists)
        capture("Single photo", in: app)
        button("message.file.", in: app).tap()
        XCTAssertTrue(app.buttons["media.close"].waitForExistence(timeout: 6))
        app.buttons["media.close"].tap()
        app.buttons["chat.header.profile"].tap()
        let photo = button("profile.photo.", in: app)
        if !photo.waitForExistence(timeout: 1) || !photo.isHittable { app.swipeUp() }
        XCTAssertTrue(photo.waitForExistence(timeout: 6))
        photo.tap()
        XCTAssertTrue(app.buttons["media.close"].waitForExistence(timeout: 6))
        capture("Photo viewer", in: app)
    }

    func testMomentRevealsAnEarlierMessageFarAboveTheLastRow() {
        let app = launch("--long-story")
        let card = button("moment.open.", in: app)
        XCTAssertTrue(card.waitForExistence(timeout: 7))
        card.tap()
        let quote = app.staticTexts["If the lighthouse flashes twice, don’t answer."]
        XCTAssertTrue(quote.wait(for: \.isHittable, toEqual: true, timeout: 7), app.debugDescription)
        XCTAssertGreaterThanOrEqual(quote.frame.minY, app.buttons["chat.header.profile"].frame.maxY - 5)
        XCTAssertFalse(app.staticTexts["Later, near the cliffs, we counted the ships. Entry 123"].isHittable)
        capture("Original message", in: app)
    }

    func testMomentOpensTheMiddleOfALongStory() {
        let app = launch("--middle-story")
        let card = button("moment.open.", in: app)
        XCTAssertTrue(card.waitForExistence(timeout: 7))
        card.tap()
        let quote = app.staticTexts["Later, near the cliffs, we counted the ships. Entry 63"]
        XCTAssertTrue(quote.wait(for: \.isHittable, toEqual: true, timeout: 7), app.debugDescription)
        XCTAssertGreaterThanOrEqual(quote.frame.minY, app.buttons["chat.header.profile"].frame.maxY - 5)
        capture("Middle of story", in: app)
        let latest = app.buttons["chat.scroll-to-bottom"]
        XCTAssertTrue(latest.waitForExistence(timeout: 4))
        latest.tap()
        let end = app.staticTexts["Later, near the cliffs, we counted the ships. Entry 123"]
        XCTAssertTrue(end.wait(for: \.isHittable, toEqual: true, timeout: 6), app.debugDescription)
    }

    func testLandscapeCardStillOpensTheOriginalMessage() {
        let app = launch("--long-story")
        let card = button("moment.open.", in: app)
        XCTAssertTrue(card.waitForExistence(timeout: 7))
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(card.wait(for: \.isHittable, toEqual: true, timeout: 5))
        card.tap()
        let quote = app.staticTexts["If the lighthouse flashes twice, don’t answer."]
        XCTAssertTrue(quote.wait(for: \.isHittable, toEqual: true, timeout: 6), app.debugDescription)
        XCTAssertGreaterThanOrEqual(quote.frame.minY, app.buttons["chat.header.profile"].frame.maxY - 5)
        XCTAssertLessThan(quote.frame.maxY, app.descendants(matching: .any)["chat.composer"].firstMatch.frame.minY)
    }

    func testMultipleMomentsAndRemovingABookmark() {
        let app = launch("--several-moments")
        let moments = app.scrollViews["home.moments"]
        XCTAssertTrue(moments.waitForExistence(timeout: 7), app.debugDescription)
        moments.swipeLeft()
        let saved = app.buttons.matching(NSPredicate(format: "label CONTAINS 'The lost compass'")).firstMatch
        XCTAssertTrue(saved.wait(for: \.isHittable, toEqual: true, timeout: 5), app.debugDescription)
        saved.tap()
        let quote = app.staticTexts["The lost compass points west."]
        XCTAssertTrue(quote.waitForExistence(timeout: 6))
        quote.press(forDuration: 0.9)
        app.buttons["Remove Bookmark"].tap()
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(moments.waitForExistence(timeout: 6))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'moment.open.'")).count, 1)
    }

    func testEditStoryCoverTitleAndChooseFromSeveralScenarios() {
        let app = launch()
        let bot = app.staticTexts["Mira"].firstMatch
        XCTAssertTrue(bot.waitForExistence(timeout: 6))
        bot.tap()
        app.buttons["chat.header.profile"].tap()
        app.buttons["History"].tap()
        let row = app.buttons.containing(.staticText, identifier: "The lighthouse").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6), app.debugDescription)
        row.press(forDuration: 0.9)
        app.buttons["Edit Story"].tap()
        let title = app.textFields["story.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 6))
        title.tap()
        title.typeText(" at dusk")
        app.buttons["Choose Cover"].tap()
        selectPhoto(at: 0, in: app)
        let save = app.buttons["Save"]
        XCTAssertTrue(save.wait(for: \.isHittable, toEqual: true, timeout: 7))
        XCTAssertTrue(save.wait(for: \.isEnabled, toEqual: true, timeout: 7))
        save.tap()
        let updated = app.buttons.containing(.staticText, identifier: "The lighthouse at dusk").firstMatch
        XCTAssertTrue(updated.waitForExistence(timeout: 5))
        capture("Story covers", in: app)
        updated.tap()
        app.buttons["New Chat"].tap()
        let options = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'scenario.start.'"))
        XCTAssertTrue(options.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(options.count, 2)
        capture("Choose a story", in: app)
        options.element(boundBy: 1).tap()
        XCTAssertTrue(app.staticTexts["chat.empty"].waitForExistence(timeout: 6))
        capture("Empty conversation", in: app)
    }

    func testCardDesigns() {
        for name in ["Harbor", "Sunset", "Lagoon", "Aurora"] {
            let app = launch("--" + name)
            let card = button("moment.open.", in: app)
            XCTAssertTrue(card.waitForExistence(timeout: 8), app.debugDescription)
            XCTAssertTrue(card.wait(for: \.isHittable, toEqual: true, timeout: 5))
            capture(name, in: app)
            app.terminate()
        }
    }

    func testCustomMomentKeepsBackgroundAndFont() {
        let app = launch()
        let options = button("moment.options.", in: app)
        func edit() {
            XCTAssertTrue(options.wait(for: \.isHittable, toEqual: true, timeout: 7))
            options.tap()
            app.buttons["Customize Card"].tap()
            XCTAssertTrue(app.navigationBars["Customize Moment"].waitForExistence(timeout: 5))
        }
        edit()
        app.buttons["Custom"].tap()
        let background = app.buttons["Choose Background"]
        if !background.exists || !background.isHittable { app.swipeUp() }
        background.tap()
        selectPhoto(at: 0, in: app)
        let remove = app.buttons["Remove Photo"]
        if !remove.waitForExistence(timeout: 2) { app.swipeUp() }
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        let font = app.buttons["moment.font"]
        if !font.exists || !font.isHittable { app.swipeUp() }
        font.tap()
        XCTAssertTrue(app.buttons["Choose Font…"].waitForExistence(timeout: 3))
        app.buttons["Mono"].tap()
        XCTAssertEqual(font.value as? String, "Mono")
        app.buttons["Save"].tap()
        edit()
        XCTAssertTrue(app.buttons["Custom"].isSelected)
        capture("Custom Photo Card", in: app)
        if !font.exists || !font.isHittable { app.swipeUp() }
        XCTAssertTrue(remove.exists)
        XCTAssertEqual(font.value as? String, "Mono")
    }

    func testEditMomentOpensOriginalAndProfileGallery() {
        let app = launch()
        let options = button("moment.options.", in: app)
        XCTAssertTrue(options.waitForExistence(timeout: 8), app.debugDescription)
        options.tap()
        app.buttons["Customize Card"].tap()
        XCTAssertTrue(app.navigationBars["Customize Moment"].waitForExistence(timeout: 5))
        app.buttons["Lagoon"].tap()
        capture("Customize", in: app)
        app.buttons["Save"].tap()
        button("moment.open.", in: app).tap()
        let quote = app.staticTexts["If the lighthouse flashes twice, don’t answer."]
        XCTAssertTrue(quote.waitForExistence(timeout: 6), app.debugDescription)
        XCTAssertTrue(app.buttons["chat.attach"].waitForExistence(timeout: 5))
        app.buttons["chat.attach"].tap()
        XCTAssertTrue(app.buttons["Photos"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Files"].exists)
        capture("Composer", in: app)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.25)).tap()
        XCTAssertTrue(app.buttons["Photos"].waitForNonExistence(timeout: 3))
        app.buttons["chat.header.profile"].tap()
        let saved = app.buttons["character.bookmarks"]
        XCTAssertTrue(saved.waitForExistence(timeout: 6), app.debugDescription)
        saved.tap()
        let photo = button("profile.photo.", in: app)
        if !photo.waitForExistence(timeout: 1) || !photo.isHittable { app.swipeUp() }
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        capture("Profile", in: app)
        photo.tap()
        XCTAssertTrue(app.buttons["media.close"].waitForExistence(timeout: 5), app.debugDescription)
        app.swipeLeft()
        app.buttons["media.close"].tap()
        let card = button("moment.open.", in: app)
        if !card.isHittable { app.swipeDown() }
        card.tap()
        XCTAssertTrue(quote.waitForExistence(timeout: 6))
    }

    func testServerPreview() {
        let app = launch("--server-preview")
        XCTAssertTrue(app.buttons["api.thinking-effort"].waitForExistence(timeout: 6))
        XCTAssertEqual(app.textFields["Base URL"].value as? String, "https://192.0.2.12:13576")
        XCTAssertTrue(app.buttons["api.model"].exists)
        let openAI = app.buttons["api.provider.openai"].frame
        let router = app.buttons["api.provider.openrouter"].frame
        XCTAssertEqual(openAI.height, router.height, accuracy: 1)
        XCTAssertEqual(openAI.width, router.width, accuracy: 1)
        capture("Edit API Server", in: app)
        let options = app.buttons["Certificate Options"]
        if !options.exists || !options.isHittable { app.swipeUp() }
        let heights = ["api.model", "api.thinking-effort", "api.custom-ca", "Certificate Options"].map {
            app.cells.containing(.any, identifier: $0).firstMatch.frame.height
        }
        XCTAssertGreaterThanOrEqual(heights[0], 44)
        for height in heights.dropFirst() { XCTAssertEqual(height, heights[0], accuracy: 1) }
        options.tap()
        XCTAssertTrue(app.buttons["Replace Certificate"].waitForExistence(timeout: 3))
        app.buttons["Remove Certificate"].tap()
        XCTAssertTrue(app.staticTexts["Remove this trusted certificate?"].waitForExistence(timeout: 4))
        app.buttons["Remove Certificate"].firstMatch.tap()
        let toggle = app.switches["api.custom-ca"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 4))
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertFalse(options.exists)

        let otherProvider = app.buttons["api.provider.openrouter"]
        if !otherProvider.isHittable { app.swipeDown() }
        otherProvider.tap()
        XCTAssertTrue(otherProvider.wait(for: \.isSelected, toEqual: true, timeout: 4))
        XCTAssertEqual(otherProvider.frame.height, router.height, accuracy: 1)
        XCTAssertEqual(otherProvider.frame.width, router.width, accuracy: 1)
        capture("Alternate provider", in: app)
    }

    func testLargerTextLetsALongModelGrowWithoutClippingTheControls() {
        let app = launch("--server-preview", "--long-model", "--light-preview",
                         "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL")
        let model = app.buttons["api.model"]
        XCTAssertTrue(model.waitForExistence(timeout: 7))
        if !model.isHittable { app.swipeUp() }
        let refresh = app.buttons["Reload Models"]
        XCTAssertTrue(refresh.isHittable)
        XCTAssertTrue(model.label.contains("Studio-Vision-1.5-30B-Instruction-Tuned-2026"))
        XCTAssertLessThanOrEqual(model.frame.maxX, refresh.frame.minX)
        XCTAssertLessThanOrEqual(model.frame.maxY, app.buttons["api.thinking-effort"].frame.minY)
        capture("Long model", in: app)
        model.tap()
        XCTAssertTrue(app.buttons["Text only"].waitForExistence(timeout: 4))
    }

    func testHomeFiltersMomentsButSearchIncludesOtherRegularFolders() {
        let app = launch()
        let card = button("moment.open.", in: app)
        XCTAssertTrue(card.waitForExistence(timeout: 7))
        app.buttons["Work"].tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Swift Mentor"].isHittable)
        app.buttons["home.search"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("compass")
        let result = app.buttons["story.search.result"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        result.tap()
        XCTAssertTrue(app.staticTexts["The lost compass points west."].waitForExistence(timeout: 6))
    }

    func testSearchOpensEarlierStoryAndBookmarksMessage() {
        let app = launch("--text-only")
        XCTAssertTrue(app.buttons["home.search"].waitForExistence(timeout: 6))
        app.buttons["home.search"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.tap()
        field.typeText("compass")
        let result = app.buttons["story.search.result"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 5), app.debugDescription)
        capture("Search", in: app)
        result.tap()
        let message = app.staticTexts["The lost compass points west."]
        XCTAssertTrue(message.waitForExistence(timeout: 6), app.debugDescription)
        XCTAssertFalse(app.buttons["chat.attach"].exists)
        message.press(forDuration: 0.8)
        app.buttons["Bookmark"].tap()
        app.buttons["chat.header.profile"].tap()
        let bookmarks = app.buttons["character.bookmarks"]
        XCTAssertTrue(bookmarks.wait(for: \.label, toEqual: "Bookmarks, 2", timeout: 5))
        bookmarks.tap()
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'moment.open.'"))
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 5))
        if cards.count < 2 { app.swipeUp() }
        XCTAssertEqual(cards.count, 2)
        XCTAssertFalse(button("profile.photo.", in: app).exists)
    }

    func testSingleScenarioChoice() {
        let app = launch("--single-scenario", "--light-preview")
        let bot = app.staticTexts["Yuki"].firstMatch
        XCTAssertTrue(bot.waitForExistence(timeout: 8))
        bot.tap()
        let start = button("scenario.start.", in: app)
        XCTAssertTrue(start.waitForExistence(timeout: 6), app.debugDescription)
        capture("Single scenario", in: app)
        start.tap()
        XCTAssertTrue(app.staticTexts["The station clock has stopped."].waitForExistence(timeout: 6))
        app.buttons["New Chat"].tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        app.buttons["Standard Chat"].tap()
        XCTAssertTrue(app.staticTexts["chat.empty"].waitForExistence(timeout: 5))
    }

    func testCreateAndReopenScenario() {
        let app = launch("--empty-home")
        app.buttons["home.add-character"].tap()
        let add = app.buttons["scenario.add"]
        for _ in 0..<4 where !add.exists || !add.isHittable { app.swipeUp() }
        add.tap()
        let done = app.navigationBars["Scenario"].buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        XCTAssertFalse(done.isEnabled)
        let title = app.textFields["scenario.title"]
        title.tap()
        title.typeText("The forest")
        let greeting = app.descendants(matching: .any)["scenario.greeting"].firstMatch
        greeting.tap()
        greeting.typeText("Follow the fireflies.")
        done.tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'The forest'")).firstMatch
        if !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.waitForExistence(timeout: 4), app.debugDescription)
        row.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.value as? String, "The forest")
        XCTAssertEqual(greeting.value as? String, "Follow the fireflies.")
    }

    func testEmptyHomeOpensCharacterEditor() {
        let app = launch("--empty-home")
        let create = app.buttons["home.add-character"]
        XCTAssertTrue(create.waitForExistence(timeout: 6))
        create.tap()
        XCTAssertTrue(app.navigationBars["New Character"].waitForExistence(timeout: 5))
    }
}
