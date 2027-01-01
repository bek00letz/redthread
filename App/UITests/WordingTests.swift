import XCTest

/// Help with a few words beside the page. The service is invented and answers only for "kept the lamp".
final class WordingTests: ModelTestCase {
    private var close: XCUIElement { window.buttons["Close"].firstMatch }
    private var ask: XCUIElement { app.buttons["Ask"].firstMatch }
    private var use: XCUIElement { app.buttons["Use"].firstMatch }
    private let way = "Another way to say this"
    private func version(_ words: String) -> XCUIElement { button(words) }

    /// Three words of the first sentence, with the keyboard alone.
    private func selectWords() {
        page.click()
        app.typeKey(.upArrow, modifierFlags: .command)
        for _ in 0..<2 { app.typeKey(.rightArrow, modifierFlags: .option) }
        app.typeKey(.rightArrow, modifierFlags: [])
        for _ in 0..<3 { app.typeKey(.rightArrow, modifierFlags: [.option, .shift]) }
    }

    /// As far as the versions. The first time it says what it sends, and somebody has to say yes.
    private func askForWords() {
        selectWords()
        choose("Edit", way)
        assertComes(close, "The help beside the page")
        if ask.waitForExistence(timeout: 2) { ask.click() }
        let yes = app.sheets.buttons.matching(NSPredicate(format: "title BEGINSWITH 'Send' OR label BEGINSWITH 'Send'")).firstMatch
        if yes.waitForExistence(timeout: 3) {
            keep("wording-question")
            yes.click()
            assertGoes(yes, "The question")
        }
        assertComes(version("looked after the lamp"), "The first version")
    }

    private func start(_ folder: String, _ size: String = "1180x760") {
        launchWithBook(folder, canAdd: true, ["RehearsalSize": size])
        addAModel()
    }

    func testAVersionIsReadInItsPlaceAndTakenWithOneUndo() {
        start("wording take")
        let before = text, place = page.frame
        askForWords()
        XCTAssertEqual(text, before, "Something changed before a version was chosen")
        XCTAssertFalse(close.frame.intersects(page.frame), "It covers the page")
        keep("wording-beside")
        app.typeKey(.downArrow, modifierFlags: [])
        wait("The first version is on the page") { self.text.contains("Ilse Brandt looked after the lamp at Larkhouse.") }
        keep("wording-on-the-page")
        app.typeKey(.downArrow, modifierFlags: [])
        wait("The next one is") { self.text.contains("Ilse Brandt minded the lamp at Larkhouse.") }
        app.typeKey(.space, modifierFlags: [])
        wait("Their own words are back") { self.text == before }
        app.typeKey(.space, modifierFlags: [])
        wait("And the version again") { self.text.contains("minded the lamp") }
        app.typeKey(.return, modifierFlags: [])
        assertGoes(close, "The help")
        XCTAssertTrue(text.contains("Ilse Brandt minded the lamp at Larkhouse."))
        wait("The page is where it was") { abs(self.page.frame.midX - place.midX) < 1 }
        app.typeKey("z", modifierFlags: .command)
        wait("One undo brings their words back") { self.text == before }
    }

    func testEscapeAndWritingOnPutTheirWordsBack() {
        start("wording leave")
        let before = text
        askForWords()
        app.typeKey(.downArrow, modifierFlags: [])
        wait("A version is on the page") { self.text.contains("looked after the lamp") }
        app.typeKey(.escape, modifierFlags: [])
        assertGoes(close, "The help")
        XCTAssertEqual(text, before)
        // The keyboard is on the page again, where the words are selected.
        app.typeKey(.rightArrow, modifierFlags: [])
        app.typeText("#")
        wait("Writing goes on behind them") { self.text.contains("kept the lamp# at Larkhouse") }
    }

    /// A click leaves the help open, for reading around the sentence. Escape on the page leaves it, as it does in the panel.
    func testAClickOnThePageLeavesItOpenAndEscapeThereClosesIt() {
        start("wording escape")
        let before = text
        askForWords()
        app.typeKey(.downArrow, modifierFlags: [])
        wait("A version is on the page") { self.text.contains("looked after the lamp") }
        let asItWas = button("As it was"), again = button("Show it again")
        assertComes(asItWas, "The way back to their own words, while a version is chosen")
        page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
        wait("Their own words are back") { self.text == before }
        XCTAssertTrue(close.exists, "The click closed it")
        wait("Nothing looks chosen any more") { !asItWas.exists && !again.exists }
        XCTAssertFalse(use.exists && use.isEnabled, "What isn't on the page could be used")
        keep("wording-after-a-click")
        // A field nearer to the keyboard has Escape first.
        app.typeKey("f", modifierFlags: .command)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(close.exists, "Escape in the find bar closed the help as well")
        app.typeKey(.escape, modifierFlags: [])
        assertGoes(close, "The help")
        XCTAssertEqual(text, before)
        app.typeText("#")
        wait("The keyboard is on the page") { self.text.contains("#") }
    }

    func testTheInspectorIsAsItWas() {
        start("wording inspector")
        showList()
        assertComes(list, "The list of people")
        askForWords()
        assertGoes(list, "The list, for as long as the help has its place,")
        close.click()
        assertComes(list, "The same page of the inspector")
        app.typeKey("i", modifierFlags: [.command, .option])
        assertGoes(list, "The inspector")
        askForWords()
        app.typeKey(.escape, modifierFlags: [])
        assertGoes(close, "The help")
        XCTAssertFalse(list.waitForExistence(timeout: 1), "The inspector stayed, and was closed before")
    }

    /// No room beside the page, so it stands below it and the lines stay as they are.
    func testInANarrowWindowNothingIsCovered() {
        start("wording narrow", "460x640")
        let width = page.frame.width
        askForWords()
        XCTAssertEqual(page.frame.width, width, accuracy: 1, "The lines are broken another way")
        app.typeKey(.downArrow, modifierFlags: [])
        wait("The version is on the page") { self.text.contains("looked after the lamp") }
        keep("wording-below")
        XCTAssertTrue(use.isHittable, "The button is cut off")
        app.typeKey(.escape, modifierFlags: [])
        assertGoes(close, "The help")
    }

    func testItIsOnlyOfferedForSelectedWords() {
        start("wording offered")
        page.click()
        app.typeKey(.upArrow, modifierFlags: .command)
        app.menuBars.menuBarItems["Edit"].click()
        XCTAssertFalse(app.menuBars.menuItems[way].firstMatch.isEnabled, "Nothing is selected")
        app.typeKey(.escape, modifierFlags: [])
        selectWords()
        app.menuBars.menuBarItems["Edit"].click()
        XCTAssertTrue(app.menuBars.menuItems[way].firstMatch.isEnabled)
        app.typeKey(.escape, modifierFlags: [])
        // And in the panel at the cursor.
        app.typeKey("/", modifierFlags: .command)
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "(label == %@ OR title == %@) AND elementType != %d", way, way, XCUIElement.ElementType.menuItem.rawValue)).firstMatch
        assertComes(row, "The row in the panel")
        row.click()
        assertComes(close, "The help beside the page")
    }

    func testWithoutAModelItSaysSo() {
        launchWithBook("wording none", canAdd: true)
        selectWords()
        choose("Edit", way)
        assertComes(button("Choose a model…"), "The way to one")
        app.typeKey(.escape, modifierFlags: [])
        assertGoes(close, "The help")
    }
}
