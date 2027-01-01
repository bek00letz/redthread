import AppKit
import XCTest

/// The boards of the book: they are there once there is something to see, draw themselves, and lead to a card and to the words of the book.
/// Every word is invented.
final class BoardTests: AppTestCase {
    private var window: XCUIElement { app.windows.firstMatch }
    private var board: XCUIElement { window.layoutAreas["People"].firstMatch }
    private var scenes: XCUIElement { window.layoutAreas["Scenes"].firstMatch }
    private var storylines: XCUIElement { window.layoutAreas["Storylines"].firstMatch }
    private func part(_ words: String) -> XCUIElement { storylines.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch }
    private var entry: XCUIElement { window.buttons["BoardRow"].firstMatch }
    private var card: XCUIElement { window.tables["Card"].firstMatch }
    private var book: String { wholeBook }

    /// Somebody on the board, by what VoiceOver says of them. A line begins with a name as well, and so does a row in the panel.
    private func thing(_ name: String) -> XCUIElement { board.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "\(name), Person")).firstMatch }
    /// A line on the board, by a word of its sentence. macOS may give the first word somebody types a capital.
    private func line(_ word: String) -> XCUIElement { board.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", word)).firstMatch }
    /// Only in the small panel. The card beside the board has words of the same kind.
    private func button(_ words: String) -> XCUIElement { app.popovers.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", words)).firstMatch }
    private func openBoard() {
        entry.click()
        assertComes(board, "The board")
    }
    /// To the nearest, with the keyboard. That is the same thread as one drawn with the pointer.
    private func tie(_ name: String) {
        choose("Tie to somebody", fromMenuOf: thing(name))
        app.typeKey(.return, modifierFlags: [])
    }
    private func middle(of element: XCUIElement) -> XCUICoordinate { element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)) }
    private func escape() { app.typeKey(.escape, modifierFlags: []) }

    func testAnEmptyBookHasNoBoard() {
        launch("board nobody")
        XCTAssertFalse(entry.exists, "Nothing is in the book, so the sidebar says nothing of a board")
        app.typeText("It rained. ")
        assertComes(entry, "The entry, with the first words, though nobody is in them")
        entry.click()
        assertComes(storylines, "The book as one picture")
        keep("Board, a book without people")
        escape()
        assertGoes(storylines, "The board")
    }

    /// Named, filled, brought to its end and taken back, all without leaving the board.
    func testAStorylineFromItsNameToItsEnd() {
        launch("board storylines", ["RehearsalSample": "cast"])
        assertComes(entry, "The entry")
        openBoard()
        window.radioButtons["Storylines"].firstMatch.click()
        assertComes(storylines, "The storylines")
        part("New storyline…").click()
        let field = window.textFields["StorylineName"].firstMatch
        assertComes(field, "The field for its name")
        app.typeText("Whose key?\r")
        assertGoes(field, "The field")
        assertComes(part("Whose key?"), "The storyline")
        let ring = part("not in Whose key?")
        assertComes(ring, "A ring at every scene")
        ring.click()
        let end = part("It comes out here")
        assertComes(end, "What else can be said of this scene")
        keep("Board, a storyline with one scene")
        end.click()
        assertComes(part("it comes out here"), "The tick")
        for _ in 0..<2 { app.typeKey("z", modifierFlags: .command) }
        assertGoes(part(", in Whose key?"), "The scene, with two undos")
        // With the keyboard: to the first scene, across to its ring, and on.
        escape()
        app.typeKey(.downArrow, modifierFlags: [])
        app.typeKey(.rightArrow, modifierFlags: [])
        app.typeKey(.return, modifierFlags: [])
        assertComes(part(", in Whose key?"), "The scene is in it")
        part(", in Whose key?").rightClick()
        choose(inOpenMenu: NSPredicate(format: "title BEGINSWITH 'Go to this'"), "The way to the scene")
        assertGoes(storylines, "The board")
    }

    func testItDrawsItselfAndEscapeLeadsBack() {
        launch("board", ["RehearsalSample": "cast"])
        assertComes(entry, "The entry, once somebody was found")
        app.typeText("Begun. ")
        entry.click()
        assertComes(board, "The board")
        assertComes(thing("Tobin"), "Tobin")
        assertComes(thing("Ilse Brandt"), "Ilse, whose brother he is")
        keep("Board, people")
        // A letter that means nothing there is not in the book either.
        app.typeText("q")
        escape()
        assertGoes(board, "The board")
        app.typeText("Then. ")
        wait("They write on where they were") { self.text.contains("Begun. Then. ") }
    }

    func testAClickOpensTheCardAndWordsLeadToThePage() {
        launch("board card", ["RehearsalSample": "cast"])
        assertComes(entry, "The entry")
        entry.click()
        assertComes(thing("Tobin"), "Tobin")
        thing("Tobin").click()
        assertComes(card, "Their card in the panel")
        XCTAssertTrue(board.exists, "Beside the board")
        // What a line says is in the book, and one click leads there.
        let line = line("are siblings")
        assertComes(line, "The line to Ilse")
        choose("Show the words", fromMenuOf: line)
        let go = button("Go to these words")
        assertComes(go, "The way to the words")
        keep("Board, the words behind a line")
        go.click()
        assertGoes(board, "The board")
        XCTAssertTrue(text.contains("Her brother Tobin was a baker"))
    }

    /// Everybody is a line there, and a scene is a stop on it.
    func testTheBoardOfScenes() {
        launch("board scenes", ["RehearsalSample": "cast"])
        assertComes(entry, "The entry")
        openBoard()
        window.radioButtons["Scenes"].firstMatch.click()
        assertComes(scenes, "The scenes")
        assertGoes(board, "The people")
        let ilse = scenes.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Ilse Brandt, Person")).firstMatch
        let first = scenes.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "kept the lamp at Larkhouse")).firstMatch
        assertComes(ilse, "Ilse")
        keep("Board, scenes")
        ilse.click()
        assertComes(card, "Their card in the panel")
        XCTAssertTrue(scenes.exists, "Beside the board")
        // On to the storylines and the people by the menu, and back with the keyboard.
        choose("View", "Go to other board")
        assertComes(storylines, "The storylines")
        choose("View", "Go to other board")
        assertComes(board, "The people")
        app.typeKey("b", modifierFlags: [.command, .option])
        assertComes(scenes, "The scenes again")
        choose("Show the words", fromMenuOf: first)
        let go = button("Go to these words")
        assertComes(go, "The way to the words")
        keep("Board, the words of a stop")
        go.click()
        assertGoes(scenes, "The scenes")
        // The next time it is the board they looked at last.
        entry.click()
        assertComes(scenes, "The scenes")
        escape()
        assertGoes(scenes, "The scenes")
    }

    func testWhoeverIsMovedStaysThere() {
        launch("board places", ["RehearsalSample": "cast"])
        assertComes(entry, "The entry")
        entry.click()
        let tobin = thing("Tobin")
        assertComes(tobin, "Tobin")
        let ilse = thing("Ilse Brandt").frame, before = tobin.frame
        drag(middle(of: tobin), to: middle(of: tobin).withOffset(CGVector(dx: 40, dy: 170)), holding: 0.2)
        wait("Tobin is where they were let go") { tobin.frame.midY > before.midY + 100 }
        XCTAssertEqual(thing("Ilse Brandt").frame.midY, ilse.midY, accuracy: 2, "Nobody else moved")
        let away = tobin.frame.midY - thing("Ilse Brandt").frame.midY
        // Escape would first let go of the card that was just moved.
        choose("View", "Board")
        assertGoes(board, "The board")
        entry.click()
        assertComes(tobin, "Tobin again")
        XCTAssertEqual(tobin.frame.midY - thing("Ilse Brandt").frame.midY, away, accuracy: 3)
        app.typeKey("z", modifierFlags: .command)
        wait("One undo puts them back") { abs(tobin.frame.midY - self.thing("Ilse Brandt").frame.midY) < abs(away) - 50 || abs(tobin.frame.midY - before.midY) < 3 }
    }

    func testTheAuthorSaysWhatTwoAre() {
        launch("board ties", ["RehearsalSample": "cast"])
        assertComes(entry, "The entry")
        openBoard()
        assertComes(thing("Greta Holm"), "Greta")
        tie("Greta Holm")
        choose(inOpenMenu: "Friends")
        assertComes(line("are friends"), "The line")
        keep("Board, two friends")
        // The line is picked, and Return shows what it says.
        app.typeKey(.return, modifierFlags: [])
        let no = button("That’s not right")
        assertComes(no, "The way to say no")
        no.click()
        assertGoes(line("are friends"), "The line")

        tie("Greta Holm")
        choose(inOpenMenu: "Own word…")
        assertComes(app.popovers.textFields.firstMatch, "The field")
        app.typeText("rival\r")
        assertComes(line("rival"), "The line with their own word")
        app.typeKey("z", modifierFlags: .command)
        assertGoes(line("rival"), "The line, with one undo")
    }

    /// The same walk as in `PinboardTests`, for the board of people: one letter at once after every way in and out.
    func testOneLetterAfterEveryWayInAndOut() {
        launch("board ways", ["RehearsalSample": "cast", "RehearsalBook": "whole"])
        let begun = "Begun [why]."
        app.typeText(begun)
        wait("The author wrote") { self.book.contains(begun) }
        assertComes(entry, "The entry")
        let start = book, sidebar = window.outlines.firstMatch, pinboard = window.layoutAreas["Pinboard"].firstMatch
        let pages = window.descendants(matching: .any)["ReadingPages"].firstMatch
        func words() {
            assertComes(line("are siblings"), "The line")
            choose("Show the words", fromMenuOf: line("are siblings"))
            assertComes(button("Go to these words"), "The words")
        }
        walk([
            ("the board, from the menu", .nowhere, { self.choose("View", "Board") }),
            ("back, from the menu", .whereTheyWrote, { self.choose("View", "Board") }),
            ("the board, from the sidebar", .nowhere, openBoard),
            ("back, with Escape", .whereTheyWrote, escape),
            ("the words behind a line", .nowhere, { self.openBoard(); words() }),
            ("the words put away", .nowhere, { self.escape(); self.assertGoes(self.button("Go to these words"), "The words"); self.assertComes(self.board, "The board") }),
            // The line is still picked. Letting go of it is a step of its own.
            ("the line let go of", .nowhere, { self.escape(); self.assertComes(self.board, "The board") }),
            ("back, once nothing is picked", .whereTheyWrote, escape),
            ("what two are, and then not", .nowhere, {
                self.openBoard()
                self.assertComes(self.thing("Greta Holm"), "Greta")
                self.tie("Greta Holm")
                self.wait("The list") { self.app.menuItems["Brother or sister"].firstMatch.exists }
                self.escape()
            }),
            ("a word of their own", .nowhere, {
                self.tie("Greta Holm")
                self.choose(inOpenMenu: "Own word…")
                self.assertComes(self.app.popovers.textFields.firstMatch, "The field")
            }),
            ("no word after all", .nowhere, { self.escape(); self.assertGoes(self.app.popovers.textFields.firstMatch, "The field") }),
            ("somebody’s card, with a click", .nowhere, { self.thing("Tobin").click(); self.assertComes(self.card, "The card") }),
            // Below everybody, where there is only ground.
            ("a click on the ground", .nowhere, { self.board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.96)).click() }),
            ("back, beside a card", .whereTheyWrote, escape),
            ("the pinboard, from the board", .nowhere, { self.openBoard(); self.choose("View", "Pinboard"); self.assertComes(pinboard, "The pinboard") }),
            ("the board, from the pinboard", .nowhere, { self.openBoard(); self.assertGoes(pinboard, "The pinboard") }),
            ("back from both", .whereTheyWrote, { self.choose("View", "Board") }),
            ("a question, from the board", .nowhere, { self.openBoard(); self.choose("View", "Ask me something"); self.assertGoes(self.board, "The board") }),
            ("the board, from a question", .nowhere, openBoard),
            ("back from the board, which came after a question", .whereTheyWrote, escape),
            ("the pages, from the board", .nowhere, { self.openBoard(); self.choose("View", "Read as pages"); self.assertComes(pages, "The pages") }),
            ("the board, from the pages", .nowhere, openBoard),
            ("back from the board, which came after the pages", .whereTheyWrote, escape),
            ("the next chapter, from the board", .onThePage, { self.openBoard(); self.app.typeKey(.downArrow, modifierFlags: [.command, .option]) }),
            ("a chapter, from the board", .onThePage, { self.openBoard(); sidebar.staticTexts["The lamp"].firstMatch.click() }),
            ("the words, followed to the page", .onThePage, { self.openBoard(); words(); self.button("Go to these words").click(); self.assertGoes(self.board, "The board") }),
            ("a search, from the board", .nowhere, { self.openBoard(); self.app.typeKey("f", modifierFlags: .command) }),
        ], begun)
        XCTAssertEqual(book.replacingOccurrences(of: "#", with: ""), start, "Everything else is as it was")
    }
}
