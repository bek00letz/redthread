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

    /// Words on the card. What is only said further on in the book begins with "Later".
    private func said(_ words: String) -> XCUIElement {
        card.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    /// A row of the card, wherever it has to be scrolled to.
    private func seen(_ name: String, _ what: String) -> XCUIElement {
        assertComes(card, "The card")
        let row = row(name, in: card)
        for _ in 0..<12 where !row.exists || !card.frame.contains(row.frame) { card.scroll(byDeltaX: 0, deltaY: -60) }
        assertComes(row, what)
        return row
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

    /// The question may be about somebody it didn't think of.
    func testAQuestionCanBeAboutSomebodyElse() {
        launch("someone", cast)
        open("Tobin")
        assertComes(question, "A question")
        XCTAssertEqual(question.value as? String, "Is this about Tobin?")
        window.buttons["Someone else…"].firstMatch.click()
        // The menu bar has the same names, under "Told by". Only what can be clicked is in the menu that is open.
        let other = item(inOpenMenu: NSPredicate(format: "title == 'Greta Holm'"), "Somebody else")
        XCTAssertFalse(app.menuItems.matching(NSPredicate(format: "title == 'Tobin'")).allElementsBoundByIndex.contains { $0.frame.width > 0 && $0.isHittable },
                       "Whoever was asked about is in the menu too")
        other?.click()
        wait("It isn’t asked any more") { !self.question.exists || self.question.value as? String != "Is this about Tobin?" }
        app.typeKey(.escape, modifierFlags: [])
        assertComes(list, "The list")
        open("Greta Holm")
        assertComes(row("red hair", in: card), "The words on the other card")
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
        correct("Somebody else is called")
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
        correct("Somebody else is called")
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
        correct("Somebody else is called")
        assertComes(places, "The places")
        app.typeText("2")
        XCTAssertEqual(text, words, "A number was written into the book")
        app.typeKey(.escape, modifierFlags: [])
        assertComes(card, "Escape leads back to the card")
        app.typeKey(.escape, modifierFlags: [])
        assertComes(list, "The list")
        XCTAssertEqual(count("Tobin"), 1, "Something was kept")
    }

    // MARK: Two who are one

    private func drop(_ name: String, on other: String) {
        let middle = CGVector(dx: 0.5, dy: 0.5)
        drag(row(name, in: list).coordinate(withNormalizedOffset: middle), to: row(other, in: list).coordinate(withNormalizedOffset: middle), holding: 0.6)
    }

    func testSomebodyDroppedOnAnotherIsTheSame() {
        launch("one of two", cast)
        showList()
        assertComes(row("Merrow", in: list), "The list")
        // A place is nobody's other name.
        drop("Larkhouse", on: "Tobin")
        XCTAssertEqual(count("Larkhouse"), 1, "A place became a person")
        drop("Merrow", on: "Tobin")
        wait("They are one, called as before") { self.count("Merrow") == 0 && self.count("Tobin") == 1 }
        app.typeKey("z", modifierFlags: .command)
        wait("One undo makes them two") { self.count("Merrow") == 1 }
        app.typeKey("z", modifierFlags: [.command, .shift])
        wait("And one again") { self.count("Merrow") == 0 }
        // Later it is taken back on the card. That is the only thing to say about the name, so a click on the button says it.
        row("Tobin", in: list).click()
        let name = seen("Merrow,", "The other name")
        name.hover()
        button(0, inRowOf: name).click()
        app.typeKey(.escape, modifierFlags: [])
        wait("They are two again") { self.list.exists && self.count("Merrow") == 1 }
    }

    func testSomebodyIsTheSameWithoutDragging() {
        launch("one of two, chosen", cast)
        open("Merrow")
        correct("This is the same")
        assertComes(window.searchFields.firstMatch, "Everybody it can be")
        app.typeText("Tob\r")
        _ = seen("Merrow,", "One of the names")
        _ = seen("Tobin,", "The other one")
        app.typeKey(.escape, modifierFlags: [])
        wait("They are one in the list") { self.list.exists && self.count("Merrow") == 0 }
    }

    // MARK: Who tells the book

    /// The narrator has a card before anybody knows who it is, and it is theirs once the author says so.
    func testTheNarratorGetsAName() {
        launch("narrator", ["RehearsalSample": "narrator"])
        open("The narrator")
        assertComes(said("green eyes"), "What they say of themselves")
        // It is the only thing to say here, so there is no menu with one entry.
        window.buttons["CardMore"].firstMatch.click()
        assertComes(window.searchFields.firstMatch, "Everybody it can be")
        app.typeText("Mer\r")
        wait("The card is Merrow’s now") { self.window.staticTexts["Merrow"].firstMatch.exists }
        assertComes(said("green eyes"), "What they said of themselves")
        app.typeKey(.escape, modifierFlags: [])
        wait("They are one in the list") { self.list.exists && self.count("The narrator") == 0 && self.count("Merrow") == 1 }
        app.typeKey("z", modifierFlags: .command)
        wait("One undo takes it back") { self.count("The narrator") == 1 }
        // The same by dropping one on the other.
        drop("Merrow", on: "The narrator")
        wait("Whoever is dropped on the narrator is the narrator") { self.count("The narrator") == 0 && self.count("Merrow") == 1 }
    }

    /// From the chapter itself: one of the book, somebody new, several chapters at once, and back.
    func testAChapterSaysWhoTellsIt() {
        launch("told-by", ["RehearsalSample": "narrator"])
        let chapters = window.outlines.firstMatch, ninth = chapters.staticTexts["The ninth chair"].firstMatch, kept = chapters.staticTexts["What I kept"].firstMatch
        func tell(_ title: String, _ chapter: XCUIElement) {
            chapter.rightClick()
            choose(inOpenMenu: "Told by", then: title)
        }
        showList()
        assertComes(row("The narrator", in: list), "Nobody knows yet who it is")
        tell("Merrow", ninth)
        wait("The other chapter is still the narrator’s") { self.count("The narrator") == 1 && self.count("Merrow") == 1 }
        tell("Somebody else…", kept)
        assertComes(window.searchFields.firstMatch, "Everybody it can be")
        app.typeText("Nilla\r")
        wait("Somebody the book doesn’t name") { self.count("Nilla") == 1 && self.count("The narrator") == 0 }
        ninth.click()
        XCUIElement.perform(withKeyModifiers: .command) { kept.click() }
        kept.rightClick()
        choose(inOpenMenu: "Told by", then: "Let the app work it out")
        wait("Both are worked out again") { self.count("The narrator") == 1 }
        app.typeKey("z", modifierFlags: .command)
        wait("One undo for both") { self.count("Nilla") == 1 && self.count("The narrator") == 0 }
        // The menu bar has the same for the chapter the author is at, without a right click.
        kept.click()
        // macOS lets go of the other chapter only once it knows that no second click comes.
        wait("The author is at that chapter alone") { self.text.contains("I kept the brass key") }
        choose("Section", "Told by", "Merrow")
        func tells(_ name: String) -> Bool {
            list.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS 'Narrator'", name)).count == 1
        }
        // Nilla stays on the list, because the author put her there.
        wait("Merrow tells this one too") { tells("Merrow") && !tells("Nilla") && self.count("Nilla") == 1 }
    }

    // MARK: Through the book

    func testASceneLeadsToItsWordsAndTheNextOne() {
        launch("scenes", cast)
        open("Ilse")
        // The last chapter, and then round to the first one.
        seen("Ilse hung the blue coat", "What she does in the last one").click()
        wait("Its chapter is on the page") { self.text.contains("Ilse hung the blue coat") }
        app.typeKey("g", modifierFlags: .command)
        wait("The next scene after the last is the first") { self.text.contains("Ilse Brandt kept the lamp") }
        XCTAssertTrue(card.exists, "The card went away")
    }

    // MARK: The loupe

    /// Counted from the trailing end. They are no elements of their own, because VoiceOver has them as actions of the row.
    private func button(_ place: Int, inRowOf words: XCUIElement) -> XCUICoordinate {
        card.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: card.frame.width - 20 - 28 * CGFloat(place), dy: words.frame.minY - card.frame.minY + 8))
    }

    func testANameLeadsToEveryPlaceAndBackToTheCard() {
        launch("loupe", cast)
        open("Tobin")
        let times = seen("5 times, first in", "How often the name is there")
        times.hover()
        button(0, inRowOf: times).click()
        let found = window.tables["Found in the project"].firstMatch
        assertComes(found, "The list of places")
        wait("As many as the card says") { self.window.staticTexts["FindStatus"].firstMatch.value as? String == "5 found" }
        app.typeKey("g", modifierFlags: .command)
        wait("The first one is on the page") { self.text.contains("Her brother Tobin") }
        app.typeKey(.escape, modifierFlags: [])
        assertGoes(found, "The list of places")
        XCTAssertTrue(card.exists, "The card went away")
        app.typeKey(.escape, modifierFlags: [])
        assertComes(list, "The keyboard was back in the card")
    }

    // MARK: From the page to a card, and writing on it

    private var head: XCUIElement { window.descendants(matching: .any)["InYourHead"].firstMatch }
    private var line: XCUIElement { head.buttons["WriteNote"].firstMatch }
    private func note(_ words: String) -> XCUIElement { head.buttons.matching(NSPredicate(format: "label == %@", words)).firstMatch }

    func testWritingOnACard() {
        launch("write on a card", cast)
        let before = text
        open("Tobin")
        assertComes(line, "The line to write on")
        line.click()
        app.typeText("Afraid of gulls")
        app.typeKey(.escape, modifierFlags: [])
        assertComes(note("Afraid of gulls"), "The note")
        XCTAssertTrue(card.exists && line.exists, "Escape ended more than the note")
        // Another one, that stays empty.
        line.click()
        app.typeKey(.escape, modifierFlags: [])
        wait("An empty one leaves nothing behind") { self.head.buttons.count == 2 }
        // The note that is there is written on in its place, and a click elsewhere ends it.
        note("Afraid of gulls").click()
        app.typeText(", and of salt")
        // Right above, between the name of the card and the notes.
        head.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 30, dy: -8)).click()
        assertComes(note("Afraid of gulls, and of salt"), "The longer note")
        XCTAssertEqual(text, before, "A letter was written into the book")
        choose("View", "Pinboard")
        assertComes(window.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Note, Afraid of gulls, and of salt'")).firstMatch, "The same note on the pinboard")
    }

    func testTheCaretInANameLeadsToTheCard() {
        launch("name to card", cast)
        showList()
        assertComes(row("Ilse", in: list), "The book is read")
        app.typeKey(.escape, modifierFlags: [])
        // The book begins with the name. Before it, the caret is in no name.
        showList()
        assertComes(list, "The list")
        app.typeKey(.escape, modifierFlags: [])
        for _ in 0..<2 { app.typeKey(.rightArrow, modifierFlags: []) }
        showList()
        assertComes(card, "The card")
        XCTAssertTrue(window.staticTexts.matching(NSPredicate(format: "value == 'Ilse Brandt'")).firstMatch.exists, "It is somebody else's")
        // The keyboard is in the card.
        app.typeKey(.escape, modifierFlags: [])
        assertComes(list, "The list")
        app.typeKey(.escape, modifierFlags: [])
        choose("View", "Show Ilse Brandt’s card")
        assertComes(card, "The card again")
    }

    /// Right clicks on the page until what it met has this in its menu.
    private func rightClickPage(until title: String) -> XCUIElement? {
        for down in stride(from: 0.04, to: 0.4, by: 0.04) {
            for right in [0.15, 0.25, 0.35, 0.5] {
                page.coordinate(withNormalizedOffset: CGVector(dx: right, dy: down)).rightClick()
                // The menu bar has an item of that name as well, which can't be clicked while it is closed.
                let items = app.menuItems.matching(NSPredicate(format: "title BEGINSWITH %@", title))
                if items.firstMatch.waitForExistence(timeout: 0.5), let item = items.allElementsBoundByIndex.first(where: { $0.frame.width > 0 && $0.isHittable }) { return item }
                app.typeKey(.escape, modifierFlags: [])
            }
        }
        return nil
    }

    func testARightClickLeadsToACardAndPutsWordsOnOne() throws {
        launch("words to card", cast)
        showList()
        assertComes(row("Ilse", in: list), "The book is read")
        app.typeKey(.escape, modifierFlags: [])
        try XCTUnwrap(rightClickPage(until: "Show "), "No name was met").click()
        assertComes(card, "The card of whoever was clicked")
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey("i", modifierFlags: [.command, .option])
        assertGoes(card, "The panel")
        try XCTUnwrap(rightClickPage(until: "Add to a card"), "No word was met").hover()
        choose(inOpenMenu: "Tobin")
        choose(inOpenMenu: "Belongings")
        assertComes(window.buttons["Show the card"].firstMatch, "Where the words went")
        XCTAssertFalse(card.exists || list.exists, "The panel opened by itself")
        window.buttons["Show the card"].firstMatch.click()
        assertComes(card, "The card")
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
