import XCTest

/// Nothing happens by itself while someone writes. See docs/DESIGN.md, "While someone writes".
final class QuietTests: AppTestCase {
    private var window: XCUIElement { app.windows.firstMatch }
    private var sidebar: XCUIElement { app.outlines.firstMatch }
    private var wordCount: XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'word' AND label CONTAINS 'chapter'")).firstMatch
    }
    private func text(_ start: String) -> XCUIElement {
        window.staticTexts.matching(NSPredicate(format: "value BEGINSWITH %@", start)).firstMatch
    }

    func testTheCountAndTheNamesWaitForARest() {
        launch("quiet count")
        app.typeText("One two three.")
        wait("The words are counted, once the hands rest") { self.wordCount.label == "3 words in this chapter" }
        app.typeText(" Four")
        // Well after everything that used to follow the letters, and well before a rest.
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(wordCount.label, "3 words in this chapter")
        XCTAssertFalse(window.staticTexts["Edited"].exists, "The title says that something is not saved")
        app.typeText(" five.")
        wait("And again") { self.wordCount.label == "5 words in this chapter" }
        // Whoever turns to the app doesn't have to wait.
        app.typeText(" Six.")
        pointElsewhere()
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)).hover()
        XCTAssertTrue(wordCount.wait(for: \.label, toEqual: "6 words in this chapter", timeout: 3))
    }

    func testTheWordAfterACrashIsGoneAtTheFirstLetterAndNothingElse() {
        launch("quiet crash", ["RehearsalSample": "novel"])
        app.typeText("Before. ")
        Thread.sleep(forTimeInterval: 1.5)
        app.terminate()
        launch("quiet crash", fresh: false)
        let back = app.buttons["Go back to last save"].firstMatch
        assertComes(back, "The word that the writing is back")
        app.typeText("A")
        assertGoes(back, "The word that the writing is back")
        app.typeText("fter. ")
        pointElsewhere()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(back.exists, "It came again, and would undo what was written since")
        XCTAssertTrue(self.text.contains("Before. After. "))
    }

    /// Another Mac's list is here, and the chapter it announces isn't.
    func testKeepingWhatIsHereInANarrowWindow() {
        for size in ["1080x760", "400x500"] {
            launch("quiet keep \(size)", ["RehearsalSample": "newer to come", "RehearsalLook": "light", "RehearsalSize": size])
            let bar = text("One part of this project may not be the latest"), keepIt = window.buttons["Keep what is here"].firstMatch
            assertComes(bar, "The bar")
            XCTAssertTrue(keepIt.isHittable && window.frame.contains(keepIt.frame), "The button is cut off")
            XCTAssertTrue(window.frame.contains(bar.frame), "The words are cut off")
            keep("keep-what-is-here-\(size)")
            keepIt.click()
            assertGoes(bar, "The bar")
            page.click()
            app.typeText("Mine. ")
            wait("It can be written in") { self.text.contains("Mine. ") }
            // A pause, in which it is saved. If it couldn't be, a bar would say so now.
            Thread.sleep(forTimeInterval: 8)
            XCTAssertFalse(text("“The Salt Ferry” can’t be saved").exists)
            keep("keep-what-is-here-\(size)-written-in")
            app.typeKey("q", modifierFlags: .command)
            XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
            launch("quiet keep \(size)", fresh: false)
            wait("It was saved") { self.text.contains("Mine. ") }
            XCTAssertFalse(bar.exists)
            app.terminate()
        }
    }

    /// One chapter is damaged, and a newer one of another may be on its way. There is one bar, so they take turns.
    func testABarWithNothingToDoDoesNotHideTheOneWithAButton() {
        launch("quiet two bars", ["RehearsalSample": "damaged and newer to come", "RehearsalLook": "light"])
        let damaged = text("One part of this project can’t be read"), late = text("One part of this project may not be the latest")
        let dismiss = window.buttons["Dismiss"].firstMatch, keepIt = window.buttons["Keep what is here"].firstMatch
        assertComes(damaged, "The bar about the damaged chapter")
        XCTAssertFalse(late.exists || keepIt.exists, "There are two at once")
        keep("two-bars-first")
        // It is about words at risk, so writing doesn't put it away, and nothing takes its place meanwhile.
        page.click()
        app.typeText("One. ")
        XCTAssertTrue(damaged.exists, "It went at a letter")
        XCTAssertFalse(late.exists, "Another came in the middle of writing")
        // Put away, the other one has its turn.
        dismiss.click()
        assertGoes(damaged, "The bar about the damaged chapter")
        assertComes(late, "The bar about the newer chapter")
        XCTAssertTrue(keepIt.isHittable, "Its button can't be used")
        keep("two-bars-second")
        page.click()
        app.typeText("Two. ")
        // Longer than a rest. Neither of them comes or goes with it.
        Thread.sleep(forTimeInterval: 6)
        XCTAssertTrue(late.exists && !damaged.exists)
        keepIt.click()
        assertGoes(late, "The bar about the newer chapter")
        // Both are done with, also after the next rest and the save that comes with it.
        page.click()
        app.typeText("Three. ")
        Thread.sleep(forTimeInterval: 8)
        XCTAssertFalse(damaged.exists || late.exists || keepIt.exists, "One of them came back")
        XCTAssertTrue(self.text.contains("One. ") && self.text.contains("Two. ") && self.text.contains("Three. "))
    }

    // MARK: Only the page

    private static let onlyPage = "Show only the page while writing"

    /// Types for longer than it takes to be steady, and with no gap that would start it anew.
    private func writeSteadily() {
        for _ in 0..<12 { app.typeText("and the tide went out ") }
        // Until it has faded.
        Thread.sleep(forTimeInterval: 1.5)
    }

    /// Whether a part of the window shows nothing but one colour. What is faded is still there for a click and for VoiceOver,
    /// so only the picture can tell.
    private func isBlank(_ part: CGRect) -> Bool {
        guard let image = window.screenshot().image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return false }
        let scale = CGFloat(image.width) / window.frame.width
        guard let cut = image.cropping(to: CGRect(x: part.minX * scale, y: part.minY * scale, width: part.width * scale, height: part.height * scale)),
              let context = CGContext(
                  data: nil, width: cut.width, height: cut.height, bitsPerComponent: 8, bytesPerRow: cut.width * 4,
                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              ) else { return false }
        context.draw(cut, in: CGRect(x: 0, y: 0, width: cut.width, height: cut.height))
        guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return false }
        var least = [255, 255, 255], most = [0, 0, 0]
        for pixel in 0..<(cut.width * cut.height) {
            for part in 0..<3 {
                let value = Int(bytes[pixel * 4 + part])
                least[part] = min(least[part], value)
                most[part] = max(most[part], value)
            }
        }
        return zip(least, most).allSatisfy { $1 - $0 <= 8 }
    }

    /// The buttons at the top, without the rounded corner, and the word count.
    private var isAppGone: Bool {
        isBlank(CGRect(x: 20, y: 14, width: 180, height: 26)) && isBlank(CGRect(x: 20, y: window.frame.height - 32, width: 180, height: 20))
    }
    private var isAppThere: Bool {
        !isBlank(CGRect(x: 20, y: 14, width: 180, height: 26)) && !isBlank(CGRect(x: 20, y: window.frame.height - 32, width: 180, height: 20))
    }

    func testOnlyThePageIsLeftWhileWriting() {
        launch("quiet alone", ["RehearsalSample": "novel", "RehearsalLook": "light"])
        wait("The words are counted") { self.wordCount.exists }
        // Off is how it starts, and then nothing happens.
        writeSteadily()
        XCTAssertTrue(isAppThere, "Something faded, and nobody asked for it")
        choose("View", Self.onlyPage)
        page.click()
        let place = page.frame
        writeSteadily()
        wait("Everything around the page is gone") { self.isAppGone }
        XCTAssertEqual(page.frame, place, "The page moved")
        let picture = XCTAttachment(screenshot: window.screenshot())
        picture.name = "only-the-page"
        picture.lifetime = .keepAlways
        add(picture)
        // Thinking for a while is no reason to come back.
        Thread.sleep(forTimeInterval: 7)
        XCTAssertTrue(isAppGone, "It came back in a pause")
        // The pointer is.
        pointElsewhere()
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)).hover()
        wait("Everything is back") { self.isAppThere }
        XCTAssertEqual(page.frame, place, "The page moved")
        // What is faded does what it always does.
        writeSteadily()
        wait("Gone again") { self.isAppGone }
        wordCount.click()
        assertComes(app.popovers.buttons["Target for this chapter"].firstMatch, "The word count")
        XCTAssertTrue(isAppThere)
        app.typeKey(.escape, modifierFlags: [])
        // It is remembered, and can be switched off.
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
        launch("quiet alone", fresh: false, ["RehearsalLook": "light"])
        wait("The words are counted") { self.wordCount.exists }
        writeSteadily()
        wait("It was remembered") { self.isAppGone }
        choose("View", Self.onlyPage)
        page.click()
        writeSteadily()
        XCTAssertTrue(isAppThere, "It was switched off")
    }

    func testWordsAtRiskBringEverythingBack() {
        launch("quiet alone at risk", ["RehearsalSample": "novel", "RehearsalLook": "light"])
        wait("The words are counted") { self.wordCount.exists }
        choose("View", Self.onlyPage)
        page.click()
        writeSteadily()
        wait("Everything around the page is gone") { self.isAppGone }
        // The file is in the Trash now. See Rehearsal for this key.
        app.typeKey("t", modifierFlags: [.control, .option, .command])
        assertComes(text("“The Salt Ferry"), "The word that it is in the Trash")
        XCTAssertTrue(isAppThere)
        writeSteadily()
        XCTAssertTrue(isAppThere, "It faded, with words at risk")
    }

    func testBothPagesStay() {
        launch("quiet alone beside", ["RehearsalSample": "novel", "RehearsalLook": "light", "RehearsalSize": "1500x760"])
        choose("Open beside", fromMenuOf: app.outlines.firstMatch.staticTexts["A letter under the chair"].firstMatch)
        let right = window.textViews.matching(NSPredicate(format: "label CONTAINS 'right page'")).firstMatch
        assertComes(right, "The second page")
        choose("View", Self.onlyPage)
        page.click()
        let places = (page.frame, right.frame)
        writeSteadily()
        wait("Everything around the pages is gone") { self.isAppGone }
        XCTAssertEqual(page.frame, places.0)
        XCTAssertEqual(right.frame, places.1)
        XCTAssertFalse(isBlank(CGRect(x: right.frame.minX - window.frame.minX, y: 80, width: right.frame.width, height: 300)), "The second page is gone")
        let picture = XCTAttachment(screenshot: window.screenshot())
        picture.name = "only-the-pages"
        picture.lifetime = .keepAlways
        add(picture)
    }
}
