import AppKit
import XCTest

/// Printing, and saving a PDF or an e-book. In a rehearsal the pages go into a file of its own: no print window opens, and nothing
/// reaches a printer. How pages look and how a PDF is written is tested in Packages/PrintedPages.
final class PagesTests: AppTestCase {
    private var window: XCUIElement { app.windows.firstMatch }
    private func words(_ part: String) -> XCUIElement {
        window.staticTexts.matching(NSPredicate(format: "value CONTAINS %@", part)).firstMatch
    }

    /// The question about holes comes first, and whoever prints goes on writing.
    func testPrinting() {
        launch("printing")
        app.menuBars.menuBarItems["File"].click()
        XCTAssertFalse(app.menuBars.menuItems["Stop printing"].exists, "There is nothing to stop")
        app.typeKey(.escape, modifierFlags: [])
        app.typeText("She wore [what coat] and left.")
        app.typeKey("p", modifierFlags: .command)
        let sheet = window.sheets.firstMatch
        assertComes(sheet.staticTexts["There is still a hole in the book"], "The word about it")
        sheet.buttons["Print anyway"].click()
        assertComes(words("Printed "), "The pages")
        XCTAssertFalse(words("Printed 0").exists)
        XCTAssertFalse(window.sheets.firstMatch.exists)
        app.typeText(" It rained.")
        wait("The page takes the words") { self.text.contains("and left. It rained.") }
    }

    /// The window is only looked at, and nothing is saved from here.
    func testChoosingPagesForAPDF() {
        launch("pdf", ["RehearsalSample": "nothing aside"])
        choose("File", "Export", "PDF…")
        let sheet = window.sheets.firstMatch, kinds = sheet.popUpButtons["Pages"].firstMatch, sizes = sheet.popUpButtons["Size"].firstMatch
        assertComes(kinds, "The choice of pages")
        XCTAssertEqual(kinds.value as? String, "Manuscript")
        let place = kinds.frame, room = sheet.frame
        kinds.click()
        choose(inOpenMenu: "Book pages")
        wait("The sizes of a book") { ["A5", "5.5 × 8.5 in"].contains(sizes.value as? String) }
        XCTAssertEqual(kinds.frame, place)
        XCTAssertEqual(sheet.frame, room, "Nothing moves")
        keepScreen("pdf-choice")
        sheet.buttons["Cancel"].click()
        assertGoes(sheet, "The window")
    }

    /// An e-book has nothing to choose, but the question about holes comes first here too. Nothing is saved from here.
    func testAnEBookAsksAboutHoles() {
        launch("ebook")
        app.typeText("She wore [what coat] and left.")
        choose("File", "Export", "EPUB…")
        let sheet = window.sheets.firstMatch
        assertComes(sheet.staticTexts["There is still a hole in the book"], "The word about it")
        sheet.buttons["Export anyway"].click()
        assertComes(sheet.staticTexts["Save the book as an e-book. Your project stays as it is."], "The window that saves")
        sheet.buttons["Cancel"].click()
        assertGoes(sheet, "The window")
    }
}
