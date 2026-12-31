import AppKit
import XCTest

/// Another name everywhere, from the card to one undo. Every word is invented, and no model helps, so every Mac finds the same.
final class RenameTests: AppTestCase {
    private var window: XCUIElement { app.windows.firstMatch }
    private var newName: XCUIElement { window.textFields["NewName"].firstMatch }
    private var list: XCUIElement { window.tables["RenameList"].firstMatch }
    private var change: XCUIElement { window.buttons["RenameEverywhere"].firstMatch }

    private func start(_ test: String) {
        launch(test, ["RehearsalSample": "cast"])
        app.typeKey("c", modifierFlags: [.command, .control])
        let row = window.tables["PeopleAndPlaces"].staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Ilse'")).firstMatch
        assertComes(row, "Ilse in the list")
        row.click()
        window.buttons["CardMore"].firstMatch.click()
        app.menuItems["Rename everywhere…"].firstMatch.click()
        assertComes(newName, "The field for the new name")
        // The keyboard is in it already.
        app.typeText("Vera Lind")
        assertComes(answer("Yes"), "The one question")
    }

    private func answer(_ title: String) -> XCUIElement { list.radioButtons[title].firstMatch }

    func testANewNameFromTheCardIsOneUndo() {
        start("rename")
        let before = text
        XCTAssertFalse(window.staticTexts["CardQuestion"].firstMatch.exists, "The card asks beside the list")
        answer("Yes").click()
        wait("It is settled") { !self.answer("Yes").exists }
        change.click()
        assertGoes(list, "The list")
        wait("The page has the new name") { self.text.contains("Vera Lind kept the lamp") && self.text.contains("Vera walked down") }
        assertComes(window.staticTexts.matching(NSPredicate(format: "value == 'Vera Lind' OR label == 'Vera Lind'")).firstMatch, "The card goes along")
        app.typeKey("z", modifierFlags: .command)
        wait("One undo for everything") { self.text == before }
    }

    func testEscapeKeepsNothing() {
        start("rename nothing")
        let before = text
        app.typeKey(.escape, modifierFlags: [])
        assertGoes(list, "The list")
        XCTAssertEqual(text, before)
        XCTAssertTrue(app.outlines.firstMatch.exists, "The chapters are back")
    }
}
