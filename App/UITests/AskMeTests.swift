import XCTest

/// A question from the author's own book, and what they jot down about it. Every word is invented.
final class AskMeTests: AppTestCase {
    private var window: XCUIElement { app.windows.firstMatch }
    private var question: XCUIElement { window.staticTexts["AskMeQuestion"].firstMatch }
    private var note: XCUIElement { window.textViews.matching(NSPredicate(format: "label BEGINSWITH %@", "Your note.")).firstMatch }
    /// All chapters with their titles.
    private var book: String { window.identifier }

    private var asked: String? { question.value as? String }
    private var place: XCUIElement { window.buttons["AskMePlace"].firstMatch }

    private func ask() {
        choose("View", "Ask me something")
        assertComes(question, "The question")
    }

    func testExportingAndATitlePageLeaveTheQuestionWhereItIs() {
        launch("ask me export", ["RehearsalSample": "cast", "RehearsalBook": "whole"])
        app.typeText("Begun [who was it]. ")
        wait("The author wrote") { self.book.contains("Begun [who was it]. ") }
        ask()
        let before = asked
        app.typeText("The one")
        for title in ["PDF…", "EPUB…", "Word…"] { exportAndCancel(title) }
        choose("Section", "Add title page")
        assertComes(window.outlines.firstMatch.staticTexts["Title page"].firstMatch, "Its row in the sidebar")
        XCTAssertEqual(asked, before)
        let written = book
        app.typeText(" with the rope")
        wait("The note goes on where it was") { self.note.value as? String == "The one with the rope" }
        XCTAssertEqual(book, written, "Nothing of it is in the book")
    }

    func testAQuestionLeadsToItsWordsAndWaitsForTheAuthor() {
        launch("ask me", ["RehearsalSample": "cast", "RehearsalBook": "whole"])
        app.typeText("Begun [who was it]. ")
        wait("The author wrote") { self.book.contains("Begun [who was it]. ") }
        let before = book
        XCTAssertFalse(question.exists, "It never comes by itself")
        ask()
        // Which of the two comes first is chance. The other one is next.
        if asked != "Who was it" { app.typeKey(.return, modifierFlags: .command) }
        wait("It is the hole, in the author's words, and there is \(asked ?? "nothing")") { self.asked == "Who was it" }
        keep("Ask me something")
        app.typeText("The one with the rope")
        wait("It is in the note") { self.note.value as? String == "The one with the rope" }
        XCTAssertEqual(book, before, "Nothing of it is in the book")

        // To the sentence, and back to the same question with the note as it was.
        place.click()
        assertGoes(question, "The question")
        ask()
        XCTAssertEqual(asked, "Who was it")
        wait("The note is as it was") { self.note.value as? String == "The one with the rope" }
        app.typeText(", then")
        wait("And goes on") { self.note.value as? String == "The one with the rope, then" }

        // The hole is offered there, so the next words fill it.
        place.click()
        assertGoes(question, "The question")
        app.typeText("A gull")
        wait("The words are where the hole was") { self.book.contains("Begun A gull. ") }
        ask()
        wait("The place nothing is said about, and there is \(asked ?? "nothing")") { self.asked == "Tell me more about Vell" }
        window.buttons.matching(NSPredicate(format: "label ENDSWITH 'ask about Vell'")).firstMatch.click()
        assertComes(window.staticTexts["AskMeNothing"].firstMatch, "That there is nothing to ask")
        let filled = book
        app.typeText("q")
        app.typeKey(.escape, modifierFlags: [])
        assertGoes(window.staticTexts["AskMeNothing"].firstMatch, "The page that asks")
        XCTAssertEqual(book, filled, "A letter there goes nowhere")
        // What was jotted down is on the pinboard.
        app.typeKey("b", modifierFlags: [.command, .control])
        assertComes(window.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Note, The one with the rope, then")).firstMatch, "The note on the pinboard")
    }
}
