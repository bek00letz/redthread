import AppKit
import XCTest

/// The board of the book's people: it is there once somebody is, draws itself, and leads to a card and to the words of the book.
/// Every word is invented.
final class BoardTests: AppTestCase {
    private var window: XCUIElement { app.windows.firstMatch }
    private var board: XCUIElement { window.layoutAreas["People"].firstMatch }
    private var entry: XCUIElement { window.buttons["BoardRow"].firstMatch }
    private var card: XCUIElement { window.tables["Card"].firstMatch }

    /// Somebody on the board, by the beginning of what VoiceOver says of them.
    private func thing(_ name: String) -> XCUIElement { board.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch }
    private func middle(of element: XCUIElement) -> XCUICoordinate { element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)) }
    private func escape() { app.typeKey(.escape, modifierFlags: []) }

    func testAnEmptyBookHasNoBoard() {
        launch("board nobody")
        app.typeText("It rained. ")
        wait("The words are there") { self.text.contains("It rained. ") }
        XCTAssertFalse(entry.exists, "Nobody is in the book, so the sidebar says nothing of a board")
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
        let line = board.buttons.matching(NSPredicate(format: "label CONTAINS 'Tobin'")).firstMatch
        assertComes(line, "The line to Ilse")
        choose("Show the words", fromMenuOf: line)
        let go = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Go to these words'")).firstMatch
        assertComes(go, "The way to the words")
        keep("Board, the words behind a line")
        go.click()
        assertGoes(board, "The board")
        XCTAssertTrue(text.contains("Her brother Tobin was a baker"))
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
}
