import AppKit
import XCTest

/// Looking back at older versions, and bringing something back.
final class VersionTests: AppTestCase {
    private var window: XCUIElement { app.windows.firstMatch }
    private var words: String { window.textViews.firstMatch.value as? String ?? "" }
    private func lookBack() {
        app.typeKey("v", modifierFlags: [.command, .control])
        assertComes(window.toolbars.buttons["Done"].firstMatch, "The older versions")
    }
    private func status(_ text: String) -> XCUIElement {
        window.staticTexts.matching(NSPredicate(format: "value CONTAINS %@", text)).firstMatch
    }

    func testBringingBackOneChapterAndUndoingIt() {
        launch("versions", ["RehearsalSample": "versions", "RehearsalLook": "light"])
        wait("The writing is there") { self.words.contains("soaked through") }
        let now = words, count = window.buttons["WordCount"].firstMatch
        wait("The words are counted") { count.exists && count.label.hasSuffix("in this chapter") }
        let length = count.label
        lookBack()
        XCTAssertFalse(count.exists, "The count is about the writing, which is out of sight")
        // The newest version, with what was cut and what was added in one text.
        wait("Both texts are on the page") { self.words.contains("wet to the knee") && self.words.contains("soaked through") }
        keep("versions")
        window.checkBoxes["Show changes"].firstMatch.click()
        wait("Only the older text") { self.words.contains("wet to the knee") && !self.words.contains("soaked through") }
        keep("versions-without-marks")
        window.buttons["Bring back this chapter"].firstMatch.click()
        assertComes(status("is back. What was here is saved as"), "The word that it is back")
        keep("versions-brought-back")
        XCTAssertTrue(status("Before bringing back").exists, "What was here is a version now")
        window.toolbars.buttons["Done"].firstMatch.click()
        wait("The chapter is the older one") { self.words.contains("wet to the knee") && !self.words.contains("soaked through") }
        app.typeKey("z", modifierFlags: .command)
        wait("One undo takes it all back") { self.words == now && count.label == length }
        count.click()
        assertComes(app.popovers.buttons["Today, 0 written"].firstMatch, "Nothing of this was writing")
    }

    func testLeavingReturnsToTheSameLine() {
        launch("versions line", ["RehearsalSample": "versions", "RehearsalSize": "1080x420"])
        wait("The writing is there") { self.words.contains("soaked through") }
        window.textViews.firstMatch.click()
        for _ in 0..<14 { app.typeKey(.downArrow, modifierFlags: []) }
        Thread.sleep(forTimeInterval: 0.6)
        let before = window.textViews.firstMatch.frame.minY, text = words
        lookBack()
        wait("The older text is there") { self.words.contains("wet to the knee") }
        app.typeKey(.downArrow, modifierFlags: [])
        app.typeKey(.escape, modifierFlags: [])
        assertGoes(window.toolbars.buttons["Done"].firstMatch, "The older versions")
        XCTAssertEqual(words, text, "Looking changes nothing")
        XCTAssertEqual(window.textViews.firstMatch.frame.minY, before, accuracy: 1, "The page moved")
        // The caret is where it was as well.
        app.typeText("Here. ")
        XCTAssertFalse(words.hasPrefix("Here."), "The caret went to the beginning")
        app.typeKey("z", modifierFlags: .command)
        wait("The words are as before") { self.words == text }
        XCTAssertEqual(window.textViews.firstMatch.frame.minY, before, accuracy: 1, "The page moved")
    }

    func testSavingAVersionByHand() {
        launch("versions by hand")
        app.typeText("The tide went out.")
        app.typeKey("s", modifierFlags: [.command, .option])
        let sheet = window.sheets.firstMatch
        assertComes(sheet, "The question for a name")
        keep("version-save")
        app.typeText("Before the storm")
        sheet.buttons["Save"].firstMatch.click()
        assertComes(status("“Before the storm” is saved"), "The word that it is saved")
        keep("version-saved")
        app.typeText(" Nobody said a word.")
        lookBack()
        assertComes(window.staticTexts["Before the storm"].firstMatch, "The version in the list")
        wait("What was added is marked") { self.words.contains("Nobody said a word.") }
        XCTAssertTrue(window.checkBoxes["Show changes"].firstMatch.isEnabled, "There is something to mark")
    }

    func testPictures() {
        for look in ["light", "dark"] {
            launch("versions pictures", ["RehearsalSample": "versions", "RehearsalLook": look])
            lookBack()
            wait("The older text is there") { self.words.contains("wet to the knee") }
            keep("versions-\(look)")
            assertReadable(window.toolbars.buttons["Done"].firstMatch, "Done, \(look),")
            // The keyboard goes to the list with a click.
            let version = window.staticTexts["Before the trip to the coast"].firstMatch
            assertReadable(version, "The chosen version, \(look),")
            version.click()
            keep("versions-with-the-keyboard-\(look)")
            assertReadable(version, "The chosen version with the keyboard, \(look),")
            app.terminate()
        }
        launch("versions narrow", ["RehearsalSample": "versions", "RehearsalLook": "light", "RehearsalSize": "420x760"])
        lookBack()
        wait("The older text is there") { self.words.contains("wet to the knee") }
        keep("versions-narrow")
        app.terminate()
        launch("versions large", ["RehearsalSample": "versions", "RehearsalLook": "light", "TextSize": "31"])
        lookBack()
        wait("The older text is there") { self.words.contains("wet to the knee") }
        keep("versions-large")
        // A chapter that was mostly rewritten starts clean.
        app.terminate()
        launch("versions rewritten", ["RehearsalSample": "versions", "RehearsalLook": "light"])
        lookBack()
        window.popUpButtons["Chapter"].firstMatch.click()
        Thread.sleep(forTimeInterval: 0.6)
        keepScreen("versions-chapters")
        app.menuItems.matching(NSPredicate(format: "title CONTAINS %@", "The door")).firstMatch.click()
        assertComes(status("mostly rewritten"), "The word that it was rewritten")
        keep("versions-rewritten")
        app.terminate()
        launch("versions none", ["RehearsalLook": "light"])
        lookBack()
        assertComes(status("No versions yet"), "What to do without versions")
        keep("versions-none")
    }

    func testAccessibility() throws {
        launch("versions audit", ["RehearsalSample": "versions"])
        lookBack()
        wait("The older text is there") { self.words.contains("wet to the knee") }
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .parentChild, .action]) { issue in
            print("AUDIT \(issue.auditType) \(issue.compactDescription) \(issue.element?.debugDescription.prefix(200) ?? "")")
            guard let element = issue.element else { return true }
            return [.window, .menuBar, .menuBarItem, .toolbar, .scrollBar, .splitter, .group, .table].contains(element.elementType)
        }
    }

    func testPicturesWithMoreContrast() throws {
        try XCTSkipUnless(NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast, "Increase contrast is off")
        for look in ["light", "dark"] {
            launch("versions contrast", ["RehearsalSample": "versions", "RehearsalLook": look])
            lookBack()
            wait("The older text is there") { self.words.contains("wet to the knee") }
            keep("versions-contrast-\(look)")
            app.terminate()
        }
    }
}
