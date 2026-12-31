import AppKit
import XCTest

/// Opening Word files, looking over what was found, and the settings for it.
final class WordTests: AppTestCase {
    private var window: XCUIElement { app.windows.firstMatch }
    private var words: String { window.textViews.firstMatch.value as? String ?? "" }
    private func text(_ part: String, in place: XCUIElement? = nil) -> XCUIElement {
        (place ?? window).staticTexts.matching(NSPredicate(format: "value CONTAINS %@", part)).firstMatch
    }
    private var rows: XCUIElement { window.outlines["LookOverRows"].firstMatch }

    private func open(_ folder: String, _ choice: String = "ask", _ more: [String: String] = [:]) {
        let values = ["RehearsalFile": Self.lateBoat, "OpeningWordFiles": choice].merging(more) { $1 }
        launch(folder, showsWindow: false, values)
    }

    func testStartWritingAndChangingTheChaptersLater() {
        open("word start")
        let start = app.buttons["Start writing"].firstMatch
        assertComes(start, "The question")
        keepScreen("word-question")
        start.click()
        assertComes(text("2 things didn’t come across"), "The bar above the page")
        wait("The text is there") { self.words.contains("Orla carried the lamp") }
        XCTAssertEqual(window.title, "The Late Boat")
        keep("word-bar")
        // What is written now has to be there after the chapters are changed.
        window.textViews.firstMatch.click()
        app.typeKey(.upArrow, modifierFlags: .command)
        app.typeText("Once, ")
        // The bar was there to be read once. Whoever writes on finds the way back in the menu.
        assertGoes(text("2 things didn’t come across"), "The bar above the page")
        choose("File", "Look over chapters and scenes")
        assertComes(rows, "The chapters and scenes")
        rows.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Scene 2, By morning")).firstMatch.click()
        app.typeKey("j", modifierFlags: .command)
        keep("word-look-over-in-book")
        window.toolbars.buttons["Done"].firstMatch.click()
        assertComes(text("The chapters and scenes are changed"), "The word that it is done")
        wait("Every word is there") { self.words.contains("Once, ") && self.words.contains("By morning the whole village") }
        app.typeKey("z", modifierFlags: .command)
        wait("One undo brings the scenes back, and the words stay") { self.words.contains("Once, ") }
    }

    /// Leaving the look at the chapters puts the author back where they wrote. See also `KeyboardTests`.
    func testWritingGoesOnAfterLookingOver() {
        open("word keyboard", "start-writing")
        app.buttons["Start writing"].firstMatch.click()
        wait("The text is there") { self.words.contains("Orla carried the lamp") }
        window.textViews.firstMatch.click()
        app.typeKey(.upArrow, modifierFlags: .command)
        app.typeText("Once ")
        for (letter, leave) in [("a", { self.app.typeKey(.escape, modifierFlags: []) }), ("b", { self.window.toolbars.buttons["Cancel"].firstMatch.click() })] {
            choose("File", "Look over chapters and scenes")
            assertComes(rows, "The chapters and scenes")
            leave()
            app.typeText(letter)
            wait("The letter is there") { self.words.contains("Once \(letter == "a" ? "a" : "ab")") }
        }
    }

    func testLookingItOverFirstWithTheKeyboard() {
        open("word look")
        assertComes(app.buttons["Look it over first"].firstMatch, "The question")
        app.typeKey("l", modifierFlags: .command)
        assertComes(rows, "The chapters and scenes")
        keep("word-look-over")
        app.typeKey(.return, modifierFlags: [])
        app.typeText("The lamp\r")
        assertComes(rows.staticTexts.matching(NSPredicate(format: "value == %@", "The lamp")).firstMatch, "The new title")
        window.radioButtons["What didn’t come across"].firstMatch.click()
        let list = window.textViews["LookOverReport"].firstMatch
        wait("The words that were left out are there") { (list.value as? String)?.contains("High water") == true }
        keep("word-left-out")
        app.typeKey(.return, modifierFlags: .command)
        wait("The book is open") { self.words.contains("Orla carried the lamp") }
    }

    func testOnlyTheTextIsAskedAboutAfterDontAskAgain() {
        open("word again", "start-writing")
        assertComes(app.buttons["Start writing"].firstMatch, "The question about blank lines")
        XCTAssertFalse(app.buttons["Look it over first"].exists)
        app.radioButtons["It is only space"].firstMatch.click()
        app.typeKey(.return, modifierFlags: [])
        wait("The book is open") { self.words.contains("Orla carried the lamp") }
    }

    func testAFileFromAnotherAppSaysWhatToDo() {
        let rich = Data("{\\rtf1 hello}".utf8).base64EncodedString()
        open("word other", "ask", ["RehearsalFile": rich, "RehearsalName": "The Late Boat.rtf"])
        assertComes(app.staticTexts["“The Late Boat” can’t be opened"].firstMatch, "The explanation")
        keepScreen("word-error")
        app.typeKey(.return, modifierFlags: [])
        app.typeKey(",", modifierFlags: .command)
        assertComes(app.radioButtons["Look it over first"].firstMatch, "The settings")
        keep("settings")
    }

    /// `Rehearsal` stands in for Pages in all of these. The real one is never started here.
    func testAPagesDocumentOpensLikeAWordFile() {
        open("pages start", "ask", ["RehearsalName": "The Late Boat.pages"])
        let start = app.buttons["Start writing"].firstMatch
        assertComes(start, "The question")
        keepScreen("pages-question")
        start.click()
        assertComes(text("3 things didn’t come across"), "The bar above the page")
        wait("The text is there") { self.words.contains("Orla carried the lamp") }
        window.buttons["Look it over"].firstMatch.click()
        assertComes(rows, "The chapters and scenes")
        window.radioButtons["What didn’t come across"].firstMatch.click()
        let list = window.textViews["LookOverReport"].firstMatch
        wait("What Pages left out is there") { (list.value as? String)?.contains("A lamp in every window.") == true }
        assertComes(text("The Pages document itself is unchanged"), "The note below the list")
        keep("pages-left-out")
    }

    /// A script comes in through the same question, the same bar and the same list.
    func testAFountainFileOpensLikeAWordFile() {
        let script = """
            Title: The late ferry

            INT. FERRY HOUSE - NIGHT

            Rain on the window. [[Or snow?]]

            ILSE
            Who left the lamp on?

            EXT. QUAY - DAY

            Nobody.
            """
        open("fountain start", "ask", ["RehearsalFile": Data(script.utf8).base64EncodedString(), "RehearsalName": "The late ferry.fountain"])
        let start = app.buttons["Start writing"].firstMatch
        assertComes(start, "The question")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "value BEGINSWITH %@", "2 scenes, ")).firstMatch.exists)
        keepScreen("fountain-question")
        start.click()
        assertComes(text("1 thing didn’t come across"), "The bar above the page")
        wait("The text is there") { self.words.contains("Who left the lamp on?") }
        window.buttons["Look it over"].firstMatch.click()
        assertComes(rows, "The scenes")
        window.radioButtons["What didn’t come across"].firstMatch.click()
        let list = window.textViews["LookOverReport"].firstMatch
        wait("The note is there") { (list.value as? String)?.contains("Or snow?") == true }
        assertComes(text("The Fountain file itself is unchanged"), "The note below the list")
        keep("fountain-left-out")
    }

    func testPagesThatMayNotBeAskedSaysWhereToAllowIt() {
        open("pages refused", "ask", ["RehearsalName": "The Late Boat.pages", "RehearsalPages": "refused"])
        assertComes(app.buttons["Open System Settings"].firstMatch, "The way to the settings")
        XCTAssertTrue(app.staticTexts["“The Late Boat” can’t be opened"].exists)
        keepScreen("pages-refused")
        app.typeKey(.escape, modifierFlags: [])
    }

    func testAMacWithoutPagesSaysWhatToDo() {
        open("pages missing", "ask", ["RehearsalName": "The Late Boat.pages", "RehearsalPages": "missing"])
        assertComes(app.staticTexts["“The Late Boat” can’t be opened"].firstMatch, "The explanation")
        XCTAssertFalse(app.buttons["Open System Settings"].exists)
        keepScreen("pages-missing")
    }

    func testPagesThatDoesNotAnswerCanBeShownOrLeft() {
        open("pages silent", "ask", ["RehearsalName": "The Late Boat.pages", "RehearsalPages": "silent"])
        XCTAssertTrue(app.buttons["Show Pages"].firstMatch.waitForExistence(timeout: 40), "It offers to look at Pages")
        keepScreen("pages-silent")
        app.typeKey(.escape, modifierFlags: [])
        wait("The window goes, and the app is usable") { !self.app.buttons["Show Pages"].exists }
    }

    func testPictures() { for look in ["light", "dark"] { pictures(look, "word-\(look)") } }
    /// The workflow turns more contrast on for this one.
    func testPicturesWithMoreContrast() { for look in ["light", "dark"] { pictures(look, "word-contrast-\(look)") } }

    private func pictures(_ look: String, _ name: String) {
        for (size, ending) in [("1000x720", ""), ("420x640", "-narrow")] {
            open("word pictures", "look-over", ["RehearsalLook": look, "RehearsalSize": size])
            let go = app.buttons["Look it over first"].firstMatch
            assertComes(go, "The question about blank lines")
            go.click()
            assertComes(rows, "The chapters and scenes")
            keep(name + ending)
            app.terminate()
        }
    }

    /// A small Word file as Word would write it: three chapters, blank lines, a table and a comment. The text was
    /// invented for this test.
    private static let lateBoat = """
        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\
        LnhtbFBLBQYAAAAABgAGAH8BAAAwCAAAAAA=
        """
}
