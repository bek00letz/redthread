import AppKit
import XCTest

/// Pinning something, giving it to somebody, and finding back to the page. Every word is invented.
final class PinboardTests: AppTestCase {
    private var window: XCUIElement { app.windows.firstMatch }
    /// By its kind as well. Once something is pinned, the row in the sidebar has the same name and comes first.
    private var board: XCUIElement { window.layoutAreas["Pinboard"].firstMatch }
    private var entry: XCUIElement { window.buttons["PinboardRow"].firstMatch }

    /// Something on the board or on a card, by the beginning of what VoiceOver says of it.
    private func thing(_ name: String, in place: XCUIElement) -> XCUIElement {
        place.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

    private func middle(of element: XCUIElement) -> XCUICoordinate { element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)) }

    func testANoteIsPinnedAndTheAuthorGoesOnWhereTheyWrote() {
        launch("pinboard")
        app.typeText("Begun. ")
        XCTAssertFalse(entry.exists, "Nothing is pinned yet, so the sidebar says nothing of it")
        choose("View", "Pinboard")
        assertComes(board, "The board")
        keep("Pinboard, empty")
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)).doubleClick()
        app.typeText("Who buys the oil?")
        app.typeKey(.escape, modifierFlags: [])
        assertComes(thing("Note, Who buys the oil?", in: board), "The note")
        assertComes(entry, "The entry in the sidebar")
        keep("Pinboard, one note")
        app.typeKey(.escape, modifierFlags: [])
        assertGoes(board, "The board")
        app.typeText("Then. ")
        wait("They write on where they were") { self.text.contains("Begun. Then. ") }
        entry.click()
        assertComes(thing("Note, Who buys the oil?", in: board), "The note")
        // A chapter leads back as well.
        window.outlines.firstMatch.staticTexts["Chapter 1"].firstMatch.click()
        assertGoes(board, "The board")
    }

    func testSomebodyIsDraggedThereAndTakesANote() {
        launch("pinboard cast", ["RehearsalSample": "cast"])
        choose("View", "Pinboard")
        assertComes(board, "The board")
        app.typeKey("c", modifierFlags: [.command, .control])
        let list = window.tables["PeopleAndPlaces"].firstMatch, tobin = thing("Tobin", in: list)
        assertComes(tobin, "Tobin in the list")
        let ground = board.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3))
        drag(middle(of: tobin), to: ground, holding: 0.5)
        assertComes(thing("Tobin", in: board), "His card on the board")

        // A note that is let go on his card is his, and lies where it lay.
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.7)).doubleClick()
        app.typeText("Afraid of gulls")
        app.typeKey(.escape, modifierFlags: [])
        let note = thing("Note, Afraid of gulls", in: board)
        assertComes(note, "The note")
        drag(middle(of: note), to: middle(of: thing("Tobin", in: board)), holding: 0.5)
        assertComes(thing("Note, Afraid of gulls, belongs to Tobin", in: board), "That it is his")
        tobin.click()
        assertComes(thing("Afraid of gulls", in: window.descendants(matching: .any)["InYourHead"].firstMatch), "The same note on his card in the panel")
        keep("Pinboard, a note that belongs to somebody")
        app.typeKey("z", modifierFlags: .command)
        wait("One undo") { !self.thing("Note, Afraid of gulls, belongs", in: self.board).exists }
    }

    /// A letter goes where the author looks: never into the book behind the board, and never to the list something came from.
    func testNoLetterGoesAstray() {
        launch("pinboard keyboard", ["RehearsalSample": "cast"])
        app.typeText("Begun. ")
        let before = text
        choose("View", "Pinboard")
        // Not waiting for anything: the next key can come at once.
        app.typeText("q")
        assertComes(board, "The board")
        app.typeKey("c", modifierFlags: [.command, .control])
        let list = window.tables["PeopleAndPlaces"].firstMatch, tobin = thing("Tobin", in: list)
        assertComes(tobin, "Tobin in the list")
        func pinTobin() {
            drag(middle(of: tobin), to: board.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)), holding: 0.5)
            assertComes(thing("Tobin", in: board), "His card on the board")
        }
        pinTobin()
        app.typeKey(.delete, modifierFlags: [])
        assertGoes(thing("Tobin", in: board), "What was just let go there")
        XCTAssertTrue(tobin.exists, "Only the card on the board is gone")
        pinTobin()

        board.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.7)).doubleClick()
        app.typeText("Afraid of gulls")
        app.typeKey(.escape, modifierFlags: [])
        thing("Note, Afraid of gulls", in: board).rightClick()
        app.menuItems["Belongs to…"].firstMatch.click()
        app.typeText("Tobin\r")
        assertComes(thing("Note, Afraid of gulls, belongs to Tobin", in: board), "That it is his, as typed right after the command")
        app.typeText("q")
        assertComes(board, "The board, which still has the keyboard")

        choose("View", "Pinboard")
        assertGoes(board, "The board")
        XCTAssertEqual(text, before, "Nothing typed on the board is in the book")
        app.typeText("Then. ")
        wait("They write on where they were") { self.text.contains("Begun. Then. ") }
    }

    // MARK: Where every letter goes

    private let whole = ["RehearsalSample": "cast", "RehearsalBook": "whole"]
    /// All chapters with their titles. The page shows only one of them.
    private var book: String { window.identifier }
    private var list: XCUIElement { window.tables["PeopleAndPlaces"].firstMatch }
    private var card: XCUIElement { window.tables["Card"].firstMatch }
    /// A sentence the question on a card quotes. Where two don't match, one click leads to its words, to change them. In any
    /// other question it only shows them.
    private var quoted: XCUIElement { window.buttons.matching(NSPredicate(format: "label CONTAINS 'red hair'")).firstMatch }

    private func escape() { app.typeKey(.escape, modifierFlags: []) }
    private func toggleBoard() { app.typeKey("b", modifierFlags: [.command, .control]) }
    private func openBoard() {
        toggleBoard()
        assertComes(board, "The board")
    }
    private func showPeople() {
        app.typeKey("c", modifierFlags: [.command, .control])
        assertComes(thing("Tobin", in: list), "Tobin in the list")
    }
    private func openTobin() {
        showPeople()
        thing("Tobin", in: list).click()
        assertComes(card, "His card")
    }
    /// Once it is said that the red hair is Tobin's, it doesn't match the black hair in the next chapter. A card asks one thing
    /// at a time: that comes when it is opened again.
    private func sayWhoseHairItIs() {
        let yes = window.buttons["Yes"].firstMatch
        assertComes(yes, "Whether the red hair is Tobin’s")
        yes.click()
        assertComes(thing("red hair, You said so", in: card), "What they said, read into the card")
        window.buttons["Back to People and places"].firstMatch.click()
        assertComes(thing("Tobin", in: list), "Tobin in the list")
        thing("Tobin", in: list).click()
        assertComes(window.buttons["Both are right"].firstMatch, "The two sentences that don’t match")
    }
    /// From the menu beside the name on a card.
    private func chooseOnCard(_ title: String) {
        window.buttons["CardMore"].firstMatch.click()
        choose(inOpenMenu: NSPredicate(format: "title BEGINSWITH %@", title), title)
    }

    /// What was before the one letter that `after` has more, or nil if that isn't all there is between them.
    private func words(before letter: Character, putInto before: String, giving after: String) -> String? {
        let start = zip(before, after).prefix { $0 == $1 }.count
        var expected = before
        expected.insert(letter, at: expected.index(expected.startIndex, offsetBy: start))
        return expected == after ? String(before.prefix(start)) : nil
    }

    func testATitlePageComesWhileTheBoardStays() {
        launch("pinboard title page", whole)
        app.typeText("Begun. ")
        wait("The author wrote") { self.book.contains("Begun. ") }
        openBoard()
        choose("Section", "Add title page")
        assertComes(window.outlines.firstMatch.staticTexts["Title page"].firstMatch, "Its row in the sidebar")
        XCTAssertTrue(board.exists, "The board stays")
        let before = book
        app.typeText("#")
        XCTAssertEqual(book, before, "Nobody writes on a page they don't see")
        toggleBoard()
        assertGoes(board, "The board")
        app.typeText("Then. ")
        wait("They write on where they were") { self.text.contains("Begun. Then. ") }
        // To write on it, they go there.
        openBoard()
        choose("Section", "Go to title page")
        assertGoes(board, "The board")
        app.typeText("Mine")
        wait("The words are on it") { self.text == "Mine\n" }
    }

    func testWordsFollowedFromACardWithTheBoardOpen() {
        launch("pinboard words", whole)
        app.typeText("Begun. ")
        wait("The author wrote") { self.book.contains("Begun. ") }
        let before = book
        openTobin()

        // A look at the words. The click in the menu leaves the keyboard on the board, which goes.
        choose("View", "Pinboard")
        assertComes(board, "The board")
        choose("Go to these words", fromMenuOf: thing("a baker", in: card))
        assertGoes(board, "The board")
        app.typeText("x")
        XCTAssertEqual(book, before, "They only looked, and the caret is elsewhere")

        // To change them. Now the letter belongs right behind the words, in whichever chapter they are.
        sayWhoseHairItIs()
        choose("View", "Pinboard")
        assertComes(board, "The board")
        assertComes(quoted, "The sentence in the question")
        quoted.click()
        assertGoes(board, "The board")
        app.typeText("#")
        wait("The letter is in the book") { self.book != before }
        let line = words(before: "#", putInto: before, giving: book)?.components(separatedBy: "\n").last
        XCTAssertEqual(line?.contains("red hair"), true, "One letter behind the words, and nothing else. It is after: \(line ?? "something else changed")")
        XCTAssertTrue(text.contains("#"), "The author sees where they type")
    }

    func testAClickElsewhereEndsANameAndTheAuthorTypesOn() {
        launch("pinboard name", whole)
        // The note of the scene is beside the board.
        app.typeKey(.rightArrow, modifierFlags: [.command, .option])
        let head = window.textViews.matching(NSPredicate(format: "label BEGINSWITH %@", "In my head")).firstMatch
        assertComes(head, "In my head")
        openBoard()
        let before = book
        for (words, x) in [("One", 0.25), ("Two", 0.75)] {
            board.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.4)).doubleClick()
            app.typeText(words)
            escape()
            assertComes(thing("Note, \(words)", in: board), "The note")
        }
        // T ties what is picked to the nearest, and Return opens the words of a thread.
        thing("Note, One", in: board).click()
        app.typeText("t\r")
        let thread = board.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Note, One to Note, Two'")).firstMatch
        assertComes(thread, "The thread")
        app.typeKey(.tab, modifierFlags: .option)
        app.typeKey(.return, modifierFlags: [])
        let field = app.popovers.textFields["A few words"].firstMatch
        assertComes(field, "The field")
        app.typeText("Paid")
        head.click()
        // Longer than the panel takes to fade, and with a T, which would begin a thread on the board. It begins with a capital,
        // because macOS may make it one, in a note as on the page.
        let words = "The gulls took it to the other side and let it go"
        app.typeText(words)
        wait("All of it is in the note, and there is \(head.value ?? "nothing")") { (head.value as? String)?.trimmingCharacters(in: .newlines) == words }
        assertGoes(field, "The field")
        wait("The thread has its words") { thread.label.contains("Paid") }
        // Once more after everything has faded.
        app.typeText("t")
        wait("The keyboard is still in the note") { (head.value as? String)?.trimmingCharacters(in: .newlines) == words + "t" }
        XCTAssertEqual(book, before, "Something was written into the book")
    }

    private enum Lands {
        /// On the board, in a list, a field or a note: anywhere but in the book.
        case nowhere
        /// Right behind the last letter of the author.
        case whereTheyWrote
        /// In a chapter they went to.
        case onThePage
    }

    private var done: XCUIElement { window.buttons["Done"].firstMatch }
    private func ask() {
        choose("View", "Ask me something")
        assertComes(window.staticTexts["AskMeQuestion"].firstMatch, "The question")
    }

    private var pages: XCUIElement { window.descendants(matching: .any)["ReadingPages"].firstMatch }
    /// A page of the book by some of its words, as VoiceOver reads it.
    private func sheet(_ words: String) -> XCUIElement {
        pages.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'ReadingPage' AND value CONTAINS %@", words)).firstMatch
    }
    private func read() {
        choose("View", "Read as pages")
        assertComes(pages.descendants(matching: .any)["ReadingPage"].firstMatch, "The pages")
    }

    func testTheBookIsReadAsPages() {
        launch("pages", whole)
        app.typeText("Begun. ")
        wait("The author wrote") { self.book.contains("Begun. ") }
        read()
        assertComes(sheet("Begun."), "The page with what they just wrote")
        keep("Pages")
        let place = window.buttons["ReadingPlace"].firstMatch, start = place.label
        app.typeKey(.end, modifierFlags: [])
        wait("The last pages") { place.label != start }
        let end = place.label
        app.typeKey(.leftArrow, modifierFlags: [])
        wait("The ones before") { place.label != end }
        app.typeKey(.home, modifierFlags: [])
        wait("The first page") { place.label.hasPrefix("Page 1 ") }
        app.typeKey(" ", modifierFlags: [])
        wait("The next ones") { place.label.hasPrefix("Pages 2 ") }
        pages.scroll(byDeltaX: 0, deltaY: 30)
        wait("The wheel turns back") { place.label.hasPrefix("Page 1 ") }

        place.click()
        let small = window.descendants(matching: .any)["WholeBook"].firstMatch
        assertComes(small, "The whole book")
        keep("Pages, the whole book")
        escape()
        assertGoes(small, "The whole book")
        XCTAssertTrue(pages.exists, "One step back, and not out")

        window.outlines.firstMatch.staticTexts["A coat on the hook"].firstMatch.click()
        let kitchen = sheet("The kitchen at Larkhouse")
        assertComes(kitchen, "The chapter that was clicked")
        app.menuBars.menuBarItems["View"].click()
        XCTAssertFalse(app.menuBars.menuItems["Bigger text"].firstMatch.isEnabled, "It would do nothing here")
        escape()
        let before = book
        kitchen.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).doubleClick()
        assertGoes(pages, "The pages")
        app.typeText("#")
        wait("The letter is in the book") { self.book != before }
        XCTAssertNotNil(words(before: "#", putInto: before, giving: book), "One letter behind the word, and nothing else")
        XCTAssertTrue(text.contains("#"), "The author sees where they type")

        read()
        choose("Section", "New chapter")
        assertGoes(pages, "The pages")
        app.typeText("Mine")
        wait("They write in the new chapter") { self.text.hasPrefix("Mine") }
    }

    /// Goes every way into the board, the question, the pages and those of the panel, and out again. After each comes one letter at once, as from
    /// someone who doesn't look, and then the whole book is compared. A new way in or out belongs here.
    func testOneLetterAfterEveryWayInAndOut() {
        launch("pinboard ways", whole)
        let begun = "Begun [why]."
        app.typeText(begun)
        wait("The author wrote") { self.book.contains(begun) }
        let start = book, sidebar = window.outlines.firstMatch, head = window.descendants(matching: .any)["InYourHead"].firstMatch
        let ground = CGVector(dx: 0.3, dy: 0.7), note = thing("Note, #", in: board)

        let ways: [(name: String, lands: Lands, go: () -> Void)] = [
            ("the board, from the menu", .nowhere, { self.choose("View", "Pinboard") }),
            ("back, from the menu", .whereTheyWrote, { self.choose("View", "Pinboard") }),
            ("the board, with its shortcut", .nowhere, toggleBoard),
            ("a new note, with a double click", .nowhere, { self.board.coordinate(withNormalizedOffset: ground).doubleClick() }),
            ("done with the note", .nowhere, escape),
            ("whom it belongs to", .nowhere, { self.assertComes(note, "The note"); self.choose("Belongs to…", fromMenuOf: note) }),
            // The first Escape empties the field.
            ("not said after all", .nowhere, { self.escape(); self.escape() }),
            ("said", .nowhere, { self.choose("Belongs to…", fromMenuOf: note); self.app.typeText("Tobin\r") }),
            ("In my head, beside the board", .nowhere, { self.app.typeKey(.rightArrow, modifierFlags: [.command, .option]) }),
            ("back to the board", .nowhere, escape),
            ("a new note, from the menu of the ground", .nowhere, {
                self.board.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.2)).rightClick()
                self.choose(inOpenMenu: "New note")
            }),
            ("done with that one", .nowhere, escape),
            // What is about the book leaves the board where it is.
            ("the book printed, from the board", .nowhere, {
                self.app.typeKey("p", modifierFlags: .command)
                self.answer("Print anyway")
                self.assertComes(self.window.staticTexts.matching(NSPredicate(format: "value CONTAINS 'Printed '")).firstMatch, "The pages")
                self.assertComes(self.board, "The board")
            }),
            ("a Word file and then not, from the board", .nowhere, { self.exportAndCancel("Word…"); self.assertComes(self.board, "The board") }),
            ("an e-book and then not, from the board", .nowhere, { self.exportAndCancel("EPUB…"); self.assertComes(self.board, "The board") }),
            ("back, with Escape", .whereTheyWrote, escape),
            ("a PDF and then not", .whereTheyWrote, { self.exportAndCancel("PDF…") }),
            ("not even past the question", .whereTheyWrote, { self.app.typeKey("p", modifierFlags: .command); self.answer("Cancel") }),
            ("the board, from the sidebar", .nowhere, { self.entry.click() }),
            ("back, with a chapter", .onThePage, { sidebar.staticTexts["The lamp"].firstMatch.click() }),
            ("the next chapter, from the board", .onThePage, { self.openBoard(); self.app.typeKey(.downArrow, modifierFlags: [.command, .option]) }),
            ("the chapter before, from the board", .onThePage, { self.openBoard(); self.app.typeKey(.upArrow, modifierFlags: [.command, .option]) }),
            ("a chapter shown on the board", .nowhere, { self.choose("Show on pinboard", fromMenuOf: sidebar.staticTexts["The lamp"].firstMatch) }),
            ("back, with the shortcut", .whereTheyWrote, toggleBoard),

            ("people and places", .nowhere, showPeople),
            ("a card", .nowhere, { self.thing("Tobin", in: self.list).click(); self.assertComes(self.card, "The card") }),
            ("a note on the card", .nowhere, { self.thing("#", in: head).click() }),
            ("done with it", .nowhere, escape),
            ("back to the list, with the button", .nowhere, { self.window.buttons["Back to People and places"].firstMatch.click() }),
            ("out of the list", .whereTheyWrote, escape),
            // In the margin after the lines, and in the empty page below them. In the middle of a word, macOS might correct the
            // half before the letter.
            ("the page, with a click in its margin, beside a card", .onThePage, {
                self.openTobin()
                self.page.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).click()
            }),
            // His card is still open, so the shortcut leads back to it and not to the list.
            ("back to his card", .nowhere, { self.app.typeKey("c", modifierFlags: [.command, .control]) }),
            ("the page, with a click below the text, beside a card", .onThePage, {
                self.page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).click()
            }),
            ("telling two apart, from the page", .nowhere, { self.chooseOnCard("This is two people") }),
            ("back to the card", .nowhere, escape),
            ("a look at words, from the board", .nowhere, {
                self.openBoard()
                self.choose("Go to these words", fromMenuOf: self.thing("a baker", in: self.card))
                self.assertGoes(self.board, "The board")
            }),
            ("back from looking", .whereTheyWrote, { self.escape(); self.assertComes(self.list, "The list"); self.escape() }),
            ("words to change, from the board", .onThePage, { self.openTobin(); self.sayWhoseHairItIs(); self.openBoard(); self.quoted.click() }),
            ("somebody shown on the board, from their card", .nowhere, { self.chooseOnCard("Show on pinboard") }),
            ("somebody dragged there", .nowhere, {
                self.window.buttons["Back to People and places"].firstMatch.click()
                let greta = self.thing("Greta", in: self.list)
                self.assertComes(greta, "Greta in the list")
                self.drag(self.middle(of: greta), to: self.board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)), holding: 0.5)
            }),
            ("back once more", .whereTheyWrote, toggleBoard),

            ("a question", .nowhere, { self.choose("View", "Ask me something") }),
            ("In my head, beside the question", .nowhere, { self.app.typeKey(.rightArrow, modifierFlags: [.command, .option]) }),
            ("back to the question", .nowhere, escape),
            ("back from the question, with Escape", .whereTheyWrote, escape),
            ("back from a question, with Done", .whereTheyWrote, { self.ask(); self.done.click() }),
            ("back from a question, from the menu", .whereTheyWrote, { self.ask(); self.choose("View", "Ask me something") }),
            ("a question, from the board", .nowhere, { self.openBoard(); self.ask() }),
            ("the book printed, from a question", .nowhere, {
                self.app.typeKey("p", modifierFlags: .command)
                self.answer("Print anyway")
                self.assertComes(self.window.staticTexts.matching(NSPredicate(format: "value CONTAINS 'Printed '")).firstMatch, "The pages")
                self.assertComes(self.done, "The question")
            }),
            ("the board, from a question", .nowhere, openBoard),
            ("back from both", .whereTheyWrote, toggleBoard),
            ("a chapter, from a question", .onThePage, { self.ask(); sidebar.staticTexts["The lamp"].firstMatch.click() }),

            ("the pages", .nowhere, read),
            ("the next ones", .nowhere, { self.app.typeKey(.rightArrow, modifierFlags: []) }),
            ("a chapter, while reading", .nowhere, { sidebar.staticTexts["The lamp"].firstMatch.click(); self.assertComes(self.pages, "The pages") }),
            ("the next chapter, while reading", .nowhere, { self.app.typeKey(.downArrow, modifierFlags: [.command, .option]); self.assertComes(self.pages, "The pages") }),
            ("the whole book", .nowhere, { self.window.buttons["ReadingPlace"].firstMatch.click() }),
            ("back to the pages", .nowhere, { self.escape(); self.assertComes(self.pages, "The pages") }),
            // Many people click twice on whatever they want to open. The second click comes to the pages that are there by then.
            ("an opening of the whole book, with a double click", .nowhere, {
                self.window.buttons["ReadingPlace"].firstMatch.click()
                let small = self.window.descendants(matching: .any)["WholeBook"].firstMatch
                self.assertComes(small, "The whole book")
                small.buttons.element(boundBy: 1).doubleClick()
                self.assertGoes(small, "The whole book")
                self.assertComes(self.pages, "The pages")
            }),
            ("a click beside the pages", .nowhere, {
                self.pages.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)).click()
                self.assertComes(self.pages, "The pages")
            }),
            ("In my head, beside the pages", .nowhere, { self.app.typeKey(.rightArrow, modifierFlags: [.command, .option]) }),
            ("back to reading", .nowhere, escape),
            ("the book printed, from the pages", .nowhere, {
                self.app.typeKey("p", modifierFlags: .command)
                self.answer("Print anyway")
                self.assertComes(self.window.staticTexts.matching(NSPredicate(format: "value CONTAINS 'Printed '")).firstMatch, "The printed pages")
                self.assertComes(self.pages, "The pages")
            }),
            ("back from the pages, with Escape", .whereTheyWrote, escape),
            ("back from the pages, with the button", .whereTheyWrote, { self.read(); self.window.buttons["ReadingBack"].firstMatch.click() }),
            ("back from the pages, from the menu", .whereTheyWrote, { self.read(); self.choose("View", "Read as pages") }),
            ("the pages, from the board", .nowhere, { self.openBoard(); self.read() }),
            ("a question, from the pages", .nowhere, ask),
            ("the pages, from a question", .nowhere, read),
            ("the board, from the pages", .nowhere, openBoard),
            ("back from all of them", .whereTheyWrote, toggleBoard),
            ("out of the pages, which came after the board", .whereTheyWrote, { self.openBoard(); self.read(); self.escape() }),
            ("out of the pages, which came after a question", .whereTheyWrote, { self.ask(); self.read(); self.window.buttons["ReadingBack"].firstMatch.click() }),
            ("out of a question, which came after the pages", .whereTheyWrote, { self.read(); self.ask(); self.escape() }),
            ("out of the board, which came after the pages", .whereTheyWrote, { self.read(); self.openBoard(); self.escape() }),
            ("a word on a page", .onThePage, {
                self.read()
                sidebar.staticTexts["A coat on the hook"].firstMatch.click()
                let kitchen = self.sheet("The kitchen at Larkhouse")
                self.assertComes(kitchen, "Its page")
                kitchen.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).doubleClick()
                self.assertGoes(self.pages, "The pages")
            }),

            ("the last places", .nowhere, { self.choose("View", "Where was I?") }),
            ("back from them", .whereTheyWrote, escape),
            ("the holes", .nowhere, { self.choose("View", "Holes") }),
            ("back from the holes", .whereTheyWrote, escape),
            ("In my head", .nowhere, { self.app.typeKey(.rightArrow, modifierFlags: [.command, .option]) }),
            ("back from the note", .whereTheyWrote, escape),
            ("the panel goes while the keyboard is in it", .whereTheyWrote, { self.showPeople(); self.app.typeKey("i", modifierFlags: [.command, .option]) }),
            ("a search, from a question", .nowhere, { self.ask(); self.app.typeKey("f", modifierFlags: .command) }),
            ("a search, from the pages", .nowhere, { self.read(); self.app.typeKey("f", modifierFlags: .command) }),
            ("a search, from the board", .nowhere, { self.openBoard(); self.app.typeKey("f", modifierFlags: .command) }),
        ]
        for way in ways {
            XCTContext.runActivity(named: way.name) { _ in
                way.go()
                let before = book
                app.typeText("#")
                guard way.lands != .nowhere else { return XCTAssertEqual(book, before, "After \(way.name) a letter went into the book") }
                wait("After \(way.name) the letter is in the book") { self.book != before }
                let words = words(before: "#", putInto: before, giving: book)
                XCTAssertNotNil(words, "After \(way.name) more than one letter changed")
                guard way.lands == .whereTheyWrote, let words else { return }
                XCTAssertTrue(words.hasSuffix("#") || words.hasSuffix(begun), "After \(way.name) the letter is somewhere else, after: \(words.suffix(30))")
            }
        }
        XCTAssertEqual(book.replacingOccurrences(of: "#", with: ""), start, "Everything else is as it was")
    }
}
