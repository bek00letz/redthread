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
}
