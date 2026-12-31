import AppKit
import XCTest

/// The list of people and places, and one card. Every word is invented, and no model helps, so every Mac finds the same.
final class PeopleTests: AppTestCase {
    private let cast = ["RehearsalSample": "cast"]
    private var window: XCUIElement { app.windows.firstMatch }
    private var list: XCUIElement { window.tables["PeopleAndPlaces"].firstMatch }
    private var card: XCUIElement { window.tables["Card"].firstMatch }
    private var question: XCUIElement { window.staticTexts["CardQuestion"].firstMatch }
    private var back: XCUIElement { window.buttons["Back to People and places"].firstMatch }

    /// A row by the beginning of what VoiceOver says of it.
    private func row(_ name: String, in table: XCUIElement) -> XCUIElement {
        table.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

    private func showList() { app.typeKey("c", modifierFlags: [.command, .control]) }

    private func open(_ name: String) {
        showList()
        assertComes(row(name, in: list), "\(name) in the list")
        row(name, in: list).click()
        assertComes(card, "The card of \(name)")
    }

    func testAFactLeadsToItsWordsAndTheCardStays() {
        launch("card", cast)
        app.typeText("Begun. ")
        wait("The author wrote") { self.text.contains("Begun. ") }
        open("Tobin")
        row("a baker", in: card).click()
        wait("Its chapter is on the page") { self.text.contains("a baker in Vell") }
        XCTAssertTrue(card.exists, "The card went away")
        // The keyboard is still in the card, so nothing that is typed replaces the words.
        app.typeText("x")
        XCTAssertTrue(text.contains("a baker in Vell"), "A letter replaced the words")
        app.typeKey(.escape, modifierFlags: [])
        assertComes(list, "The list")
        app.typeKey(.escape, modifierFlags: [])
        app.typeText("Then. ")
        // They only looked, so they go on where they wrote, and the words are as they were.
        wait("The page has the keyboard") { self.text.contains("Begun. Then. ") }
        showList()
        assertComes(row("Tobin", in: list), "The list")
        row("Tobin", in: list).click()
        assertComes(card, "The card")
        row("a baker", in: card).click()
        wait("The words are still in the book") { self.text.contains("a baker in Vell") }
    }

    func testAnsweringIsAnUndo() {
        launch("answer", cast)
        open("Tobin")
        assertComes(question, "A question")
        let asked = question.value as? String
        window.buttons["Don’t ask this"].firstMatch.click()
        wait("It is gone") { !self.question.exists || self.question.value as? String != asked }
        app.typeKey("z", modifierFlags: .command)
        wait("It is back after an undo") { self.question.exists }
    }

    func testNothingAboutPeopleComesBackByItself() {
        launch("card again", cast)
        open("Larkhouse")
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
        launch("card again", fresh: false)
        XCTAssertFalse(card.exists || list.exists || question.exists, "The panel came back by itself")
        showList()
        assertComes(row("Tobin", in: list), "It opens on the list")
    }

    func testAnEmptyBookSaysSo() {
        launch("nobody")
        showList()
        assertComes(list.staticTexts.matching(NSPredicate(format: "value BEGINSWITH %@", "No people or places yet")).firstMatch, "A word about it")
    }

    // MARK: Several with one name

    private var places: XCUIElement { window.tables["TellApart"].firstMatch }
    private var keepApart: XCUIElement { window.buttons["KeepApart"].firstMatch }

    /// What the menu beside the name on a card offers.
    private func correct(_ title: String) {
        window.buttons["CardMore"].firstMatch.click()
        let item = app.menuItems.matching(NSPredicate(format: "title BEGINSWITH %@", title)).firstMatch
        assertComes(item, "“\(title)” in the menu")
        item.click()
    }

    /// Everybody with this name in the list.
    private func count(_ name: String) -> Int {
        list.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", name)).count
    }

    func testTwoAreToldApartAndAreOneAgain() {
        launch("apart", cast)
        open("Tobin")
        correct("This is two people")
        assertComes(places, "The places")
        XCTAssertFalse(keepApart.isEnabled, "There is nothing to keep yet")
        // Return opens a chapter, and 2 gives the chosen one to the other one.
        app.typeKey(.downArrow, modifierFlags: [])
        app.typeText("2")
        wait("It can be kept") { self.keepApart.isEnabled }
        keepApart.click()
        assertComes(card, "The card")
        app.typeKey(.escape, modifierFlags: [])
        assertComes(list, "The list")
        wait("There are two") { self.count("Tobin") == 2 }
        app.typeKey("z", modifierFlags: .command)
        wait("One undo makes them one") { self.count("Tobin") == 1 }
        app.typeKey("z", modifierFlags: [.command, .shift])
        wait("And two again") { self.count("Tobin") == 2 }
        row("Tobin", in: list).click()
        correct("This is the same person as")
        app.typeKey(.escape, modifierFlags: [])
        wait("They are joined") { self.list.exists && self.count("Tobin") == 1 }
    }

    func testWritingAndEscapeKeepNothing() {
        launch("apart quiet", cast)
        open("Tobin")
        correct("This is two people")
        assertComes(places, "The places")
        app.typeKey(.downArrow, modifierFlags: [])
        app.typeText("2")
        wait("It can be kept") { self.keepApart.isEnabled }
        page.click()
        app.typeText("Then. ")
        wait("The page has the letters") { self.text.contains("Then. ") }
        XCTAssertTrue(places.exists && keepApart.isEnabled, "What they said so far is gone")
        window.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Back to the card'")).firstMatch.click()
        assertComes(card, "The card")
        // The keyboard was on the page. Now it is here, so a number is an answer and no letter in the book.
        let words = text
        correct("This is two people")
        assertComes(places, "The places")
        app.typeText("2")
        XCTAssertEqual(text, words, "A number was written into the book")
        app.typeKey(.escape, modifierFlags: [])
        assertComes(card, "Escape leads back to the card")
        app.typeKey(.escape, modifierFlags: [])
        assertComes(list, "The list")
        XCTAssertEqual(count("Tobin"), 1, "Something was kept")
    }

    // MARK: Pictures

    private func pictures(_ name: String, _ look: [String: String]) {
        launch("people \(name)", cast.merging(look) { $1 })
        showList()
        assertComes(row("Tobin", in: list), "The list")
        keep("people \(name)")
        row("Tobin", in: list).click()
        assertComes(card, "The card")
        keep("card \(name)")
        app.terminate()
    }

    func testPictures() {
        for look in ["light", "dark"] { pictures(look, ["RehearsalLook": look]) }
        pictures("large", ["RehearsalLook": "light", "TextSize": "31"])
        pictures("narrow", ["RehearsalLook": "light", "RehearsalSize": "380x640"])
    }

    func testPicturesWithMoreContrast() throws {
        try XCTSkipUnless(NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast, "Increase contrast is off")
        for look in ["light", "dark"] { pictures("contrast-\(look)", ["RehearsalLook": look]) }
    }
}
