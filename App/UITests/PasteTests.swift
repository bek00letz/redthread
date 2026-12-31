import AppKit
import XCTest

/// Pasting in the real, sandboxed app. What stays behind is said in one quiet line. Every word is invented.
@MainActor
final class PasteTests: AppTestCase {
    private var window: XCUIElement { app.windows.firstMatch }
    private func line(_ part: String) -> XCUIElement {
        window.staticTexts.matching(NSPredicate(format: "value CONTAINS %@", part)).firstMatch
    }
    private var footnote: XCUIElement {
        window.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Footnote 1")).firstMatch
    }
    private var boat: XCUIElement {
        window.images.matching(NSPredicate(format: "label CONTAINS %@", "A small boat")).firstMatch
    }

    /// What Word puts on the clipboard for a sentence with a footnote and a comment.
    private func copyInWord() {
        let rich = #"""
            {\rtf1\ansi\deff0{\fonttbl{\f0 Times New Roman;}}\pard The ferry came at noon{\super\chftn{\footnote\pard\plain {\super\chftn} Two hours late.}}, {\*\atrfstart 1}and nobody waved{\*\atrfend 1}{\*\atnid AB}{\*\atnauthor A reader}\chatn{\*\annotation{\*\atnref 1}Would they not?}.\par}
            """#
        let board = NSPasteboard.general
        board.clearContents()
        board.setData(Data(rich.utf8), forType: .rtf)
        board.setString("The ferry came at noon1, and nobody waved.", forType: .string)
    }

    func testPastingFromAWordFileWithAFootnoteAndAComment() {
        for look in ["light", "dark"] {
            copyInWord()
            launch("paste \(look)", ["RehearsalLook": look])
            app.typeKey("v", modifierFlags: .command)
            let said = line("1 comment didn’t come across. It’s still in the original.")
            assertComes(said, "The quiet line")
            // Long enough to be read, and measured before it goes.
            assertReadable(said, "The quiet line, \(look),")
            keep("paste-quiet-line-\(look)")
            XCTAssertTrue(text.hasPrefix("The ferry came at noon") && text.contains(", and nobody waved."), text)
            XCTAssertFalse(text.contains("Would they not"))
            assertGoes(said, "The quiet line")

            // The line never took the keyboard, and the note came along.
            app.typeText("Then")
            wait("Typing goes on after what was pasted") { self.text.contains("Then") }
            footnote.click()
            let note = app.popovers.textViews.firstMatch
            assertComes(note, "The note")
            XCTAssertEqual(note.value as? String, "Two hours late.\n")
            app.typeKey(.escape, modifierFlags: [])
            assertGoes(note, "The note")
            app.terminate()
        }
    }

    func testCopyingAPictureFromOneBookToAnother() {
        launch("paste between", ["RehearsalSample": "notes and pictures", "RehearsalSize": "1080x1000"])
        window.outlines.staticTexts["The chart"].firstMatch.click()
        wait("The chapter is open") { self.text.hasPrefix("The chart had been drawn") }
        page.click()
        app.typeKey("a", modifierFlags: .command)
        app.typeKey("c", modifierFlags: .command)

        app.typeKey("n", modifierFlags: .command)
        wait("The other book is in front, and empty") { self.app.windows.count == 2 && !self.text.contains("The chart") }
        XCTAssertFalse(boat.exists)
        app.typeKey("v", modifierFlags: .command)
        assertComes(boat, "The picture")
        // One of the two has no file in the first book either. If the other had lost its own, there would be two.
        let said = line("The file of 1 picture is missing")
        assertComes(said, "The quiet line")
        keep("paste-picture-in-another-book")
        assertGoes(said, "The quiet line")

        app.typeKey("z", modifierFlags: .command)
        assertGoes(boat, "The picture, with one undo,")
        app.typeKey("z", modifierFlags: [.command, .shift])
        assertComes(boat, "The picture, with Redo,")
    }
}
