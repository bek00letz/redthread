import AppKit
import XCTest

/// Taking pictures out of a book for good.
final class PictureRoomTests: AppTestCase {
    private var window: XCUIElement { app.windows.firstMatch }
    private var sheet: XCUIElement { window.sheets.firstMatch }
    private var boat: XCUIElement {
        window.images.matching(NSPredicate(format: "label BEGINSWITH %@", "Picture, A small boat")).firstMatch
    }
    private var note: XCUIElement {
        window.images.matching(NSPredicate(format: "label BEGINSWITH %@", "This picture was removed. Picture, A small boat")).firstMatch
    }
    private func words(_ part: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "value CONTAINS %@", part)).firstMatch
    }

    private func open(_ folder: String, sample: String = "older pictures", look: String = "light") {
        launch(folder, ["RehearsalSample": sample, "RehearsalLook": look, "RehearsalSize": "1080x1000"])
    }

    func testFreeingUpSpace() {
        for look in ["light", "dark"] {
            open("room \(look)", look: look)
            choose("File", "Free up space…")
            assertComes(sheet, "The list of pictures")
            let boxes = sheet.checkBoxes.matching(NSPredicate(format: "label BEGINSWITH %@", "Picture, "))
            wait("Both pictures are listed") { boxes.count == 2 }
            XCTAssertFalse(sheet.buttons["Remove"].firstMatch.isEnabled, "Nothing is chosen at first")
            keep("free-up-space-\(look)")
            boxes.element(boundBy: 0).click()
            assertComes(sheet.buttons["Remove 1 picture"].firstMatch, "The button for one")
            sheet.checkBoxes["Choose all"].firstMatch.click()
            assertComes(sheet.buttons["Remove 2 pictures"].firstMatch, "The button for both")
            keep("free-up-space-chosen-\(look)")
            sheet.buttons["Remove 2 pictures"].firstMatch.click()
            assertGoes(sheet, "The list")
            assertComes(words("smaller."), "How much room it made")
            choose("File", "Free up space…")
            assertComes(words("There is no space to free up"), "That there is nothing to gain")
            keep("free-up-space-nothing-\(look)")
            app.terminate()
        }
    }

    func testEscapeRemovesNothing() {
        open("room escape")
        choose("File", "Free up space…")
        assertComes(sheet, "The list of pictures")
        sheet.checkBoxes["Choose all"].firstMatch.click()
        app.typeKey(.escape, modifierFlags: [])
        assertGoes(sheet, "The list")
        choose("File", "Free up space…")
        assertComes(sheet.checkBoxes["Choose all"].firstMatch, "The same list")
    }

    func testRemovingOneFromAllVersions() {
        open("room one")
        window.outlines.staticTexts["The chart"].firstMatch.click()
        assertComes(boat, "The picture")
        choose("Remove from all versions…", fromMenuOf: boat)
        assertComes(words("2 older versions have it too."), "The question")
        keep("remove-picture-question")
        app.typeKey(.escape, modifierFlags: [])
        assertGoes(sheet, "The question")
        XCTAssertTrue(boat.exists, "Cancel removes nothing")

        choose("Remove from all versions…", fromMenuOf: boat)
        assertComes(sheet.buttons["Remove"].firstMatch, "The question")
        sheet.buttons["Remove"].firstMatch.click()
        assertGoes(boat, "The picture")
        page.click()
        app.typeKey("z", modifierFlags: .command)
        assertComes(note, "The note in its place")
        keep("removed-picture-note")
    }
}
