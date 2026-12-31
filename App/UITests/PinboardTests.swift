import AppKit
import XCTest

/// Pinning something, giving it to somebody, and finding back to the page. Every word is invented.
final class PinboardTests: AppTestCase {
    private var window: XCUIElement { app.windows.firstMatch }
    private var board: XCUIElement { window.descendants(matching: .any)["Pinboard"].firstMatch }
    private var entry: XCUIElement { window.buttons["PinboardRow"].firstMatch }

    /// Something on the board or on a card, by the beginning of what VoiceOver says of it.
    private func thing(_ name: String, in place: XCUIElement) -> XCUIElement {
        place.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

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
        window.outlines.firstMatch.staticTexts["The crossing"].firstMatch.click()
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
        tobin.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.3, thenDragTo: ground)
        assertComes(thing("Tobin", in: board), "His card on the board")

        // A note that is let go on his card is his, and lies where it lay.
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.7)).doubleClick()
        app.typeText("Afraid of gulls")
        app.typeKey(.escape, modifierFlags: [])
        let note = thing("Note, Afraid of gulls", in: board)
        assertComes(note, "The note")
        note.press(forDuration: 0.3, thenDragTo: thing("Tobin", in: board))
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
            tobin.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.3, thenDragTo: board.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)))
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
}
