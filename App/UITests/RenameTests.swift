import AppKit
import XCTest

/// Another name everywhere, from the card to one undo. Every word is invented, and no model helps, so every Mac finds the same.
final class RenameTests: AppTestCase {
    private var window: XCUIElement { app.windows.firstMatch }
    private var newName: XCUIElement { window.textFields["NewName"].firstMatch }
    private var list: XCUIElement { window.tables["RenameList"].firstMatch }
    private var change: XCUIElement { window.buttons["RenameEverywhere"].firstMatch }

    /// - Parameter words: written on the page first.
    private func start(_ test: String, writing words: String? = nil) {
        launch(test, ["RehearsalSample": "cast", "RehearsalBook": "whole"])
        if let words {
            app.typeText(words)
            wait("The author wrote") { self.text.contains(words) }
        }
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

    func testAQuestionThatIsOpenGoesOnWithTheNewName() {
        start("rename while asked", writing: "Begun [what did Ilse Brandt lose]. ")
        let question = window.staticTexts["AskMeQuestion"].firstMatch
        let note = window.textViews.matching(NSPredicate(format: "label BEGINSWITH %@", "Your note.")).firstMatch
        choose("View", "Ask me something")
        assertComes(question, "The question")
        XCTAssertTrue(list.exists, "The list stays beside it")
        // Which one comes first is chance.
        if question.value as? String != "What did Ilse Brandt lose" { app.typeKey(.return, modifierFlags: .command) }
        wait("It is the hole") { question.value as? String == "What did Ilse Brandt lose" }
        app.typeText("Ilse Brandt lost a key")
        wait("It is in the note") { note.value as? String == "Ilse Brandt lost a key" }
        assertComes(answer("Yes"), "The one question of the list")
        answer("Yes").click()
        wait("It is settled") { !self.answer("Yes").exists }
        change.click()
        assertGoes(list, "The list")
        wait("The question has the new name") { question.value as? String == "What did Vera Lind lose" }
        wait("And so has the note") { note.value as? String == "Vera Lind lost a key" }
        // All chapters with their titles.
        wait("The hole has it too") { self.window.identifier.contains("Begun [what did Vera Lind lose]. ") }
        let book = window.identifier
        app.typeText(" twice")
        wait("The keyboard is in the note again") { note.value as? String == "Vera Lind lost a key twice" }
        XCTAssertEqual(window.identifier, book, "Nothing of it is in the book")
    }

    /// The book is read again some seconds after the change, and only then knows the new name. A list opened before that stays, and goes on with them.
    func testASecondListStaysOpenWhileTheBookIsReadAgain() {
        start("rename twice")
        answer("Yes").click()
        wait("It is settled") { !self.answer("Yes").exists }
        change.click()
        assertGoes(list, "The list")
        wait("The page has the new name") { self.text.contains("Vera Lind kept the lamp") }
        // The card is hers still, and has the new name before the book was read again.
        window.buttons["CardMore"].firstMatch.click()
        app.menuItems["Rename everywhere…"].firstMatch.click()
        assertComes(newName, "The field for the new name")
        app.typeText("Signe Vos")
        // The answer from before holds for the new name too, so the question goes with the next reading, if it was there at all.
        _ = answer("Yes").waitForExistence(timeout: 2)
        assertGoes(answer("Yes"), "The question, once the book is read again")
        wait("The second list is still open and finds them") { self.list.exists && self.change.isEnabled }
        XCTAssertEqual(newName.value as? String, "Signe Vos")
        change.click()
        assertGoes(list, "The second list")
        wait("The page has the second name") { self.text.contains("Signe Vos kept the lamp") }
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
