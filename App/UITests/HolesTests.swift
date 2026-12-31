import AppKit
import XCTest

/// Leaving something open and writing on, and setting words loose. Every word is invented.
final class HolesTests: AppTestCase {
    private var window: XCUIElement { app.windows.firstMatch }
    private var list: XCUIElement { window.tables["Holes"].firstMatch }

    private func row(_ title: String) -> XCUIElement { window.outlines.firstMatch.staticTexts[title].firstMatch }

    func testAHoleIsFilledFromTheList() {
        launch("holes")
        app.menuBars.menuBarItems["View"].click()
        XCTAssertFalse(app.menuBars.menuItems["Holes"].exists, "There is no list before the first hole")
        app.typeKey(.escape, modifierFlags: [])
        let open = "She wore [what coat] and left.\n"
        app.typeText("She wore [what coat] and left.")
        XCTAssertEqual(text, open)
        choose("View", "Holes")
        assertComes(list, "The list")
        list.staticTexts.matching(NSPredicate(format: "value == %@", "what coat")).firstMatch.click()
        app.typeText("an oilskin")
        wait("The words took its place") { self.text == "She wore an oilskin and left.\n" }
        app.typeKey("z", modifierFlags: .command)
        wait("One undo") { self.text == open }

        app.typeKey("e", modifierFlags: [.command, .shift])
        let sheet = window.sheets.firstMatch
        assertComes(sheet.staticTexts["There is still a hole in the book"], "The word about it")
        sheet.buttons["Show it"].click()
        assertGoes(sheet, "The question")
        assertComes(list, "The list")
    }

    func testDraggedWordsWaitUnderNotPlaced() {
        launch("loose", ["RehearsalSample": "nothing aside"])
        row("The crossing").click()
        wait("The chapter is open") { self.text.hasPrefix("The Marrow") }
        XCTAssertFalse(row("Not placed").exists)
        let before = text, words = before.components(separatedBy: "\n")[1]
        // In the second line of the second paragraph.
        let place = window.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 507, dy: 292))
        place.click()
        app.typeKey(.upArrow, modifierFlags: .option)
        app.typeKey(.downArrow, modifierFlags: [.option, .shift])
        // The toolbar takes no words. They stay, and stay selected.
        drag(place, to: window.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.03)), holding: 0.5)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(text, before, "Words were lost that nobody took")
        XCTAssertFalse(row("Not placed").exists)
        drag(place, to: row("Chapter 3").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)), holding: 1)
        assertComes(row("Not placed"), "Its heading")
        XCTAssertEqual(text, before.replacingOccurrences(of: words + "\n", with: ""), "Only these words left the page, and once")
        app.typeKey("z", modifierFlags: .command)
        wait("One undo") { self.text == before }
        assertGoes(row("Not placed"), "Its heading")
        // The same with the menu.
        app.typeKey(.downArrow, modifierFlags: [.option, .shift])
        choose("Section", "Set as loose scene")
        assertComes(row("Not placed"), "Its heading")
    }
}
