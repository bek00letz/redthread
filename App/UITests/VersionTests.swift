import AppKit
import XCTest

/// Looking back at older versions, and bringing something back.
final class VersionTests: AppTestCase {
    private var window: XCUIElement { app.windows.firstMatch }
    private var words: String { window.textViews.firstMatch.value as? String ?? "" }
    private func lookBack() {
        app.typeKey("v", modifierFlags: [.command, .control])
        XCTAssertTrue(window.toolbars.buttons["Done"].firstMatch.waitForExistence(timeout: 10))
    }
    private func status(_ text: String) -> XCUIElement {
        window.staticTexts.matching(NSPredicate(format: "value CONTAINS %@", text)).firstMatch
    }

    func testBringingBackOneChapterAndUndoingIt() {
        launch("versions", ["RehearsalSample": "versions", "RehearsalLook": "light"])
        wait("The writing is there") { self.words.contains("soaked through") }
        let now = words
        lookBack()
        // The newest version, with what was cut and what was added in one text.
        wait("Both texts are on the page") { self.words.contains("wet to the knee") && self.words.contains("soaked through") }
        keep("versions")
        window.checkBoxes["Show changes"].firstMatch.click()
        wait("Only the older text") { self.words.contains("wet to the knee") && !self.words.contains("soaked through") }
        keep("versions-without-marks")
        window.buttons["Bring back this chapter"].firstMatch.click()
        XCTAssertTrue(status("is back. What was here is saved as").waitForExistence(timeout: 15))
        keep("versions-brought-back")
        XCTAssertTrue(status("Before bringing back").exists, "What was here is a version now")
        window.toolbars.buttons["Done"].firstMatch.click()
        wait("The chapter is the older one") { self.words.contains("wet to the knee") && !self.words.contains("soaked through") }
        app.typeKey("z", modifierFlags: .command)
        wait("One undo takes it all back") { self.words == now }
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
        XCTAssertTrue(window.toolbars.buttons["Done"].firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertEqual(words, text, "Looking changes nothing")
        XCTAssertEqual(window.textViews.firstMatch.frame.minY, before, accuracy: 1)
        // The caret is where it was as well.
        app.typeText("Here. ")
        XCTAssertFalse(words.hasPrefix("Here."))
        app.typeKey("z", modifierFlags: .command)
        wait("The words are as before") { self.words == text }
        XCTAssertEqual(window.textViews.firstMatch.frame.minY, before, accuracy: 1)
    }

    func testSavingAVersionByHand() {
        launch("versions by hand")
        app.typeText("The tide went out.")
        app.typeKey("s", modifierFlags: [.command, .option])
        let sheet = window.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        keep("version-save")
        app.typeText("Before the storm")
        sheet.buttons["Save"].firstMatch.click()
        XCTAssertTrue(status("“Before the storm” is saved").waitForExistence(timeout: 15))
        keep("version-saved")
        app.typeText(" Nobody said a word.")
        lookBack()
        XCTAssertTrue(window.staticTexts["Before the storm"].firstMatch.waitForExistence(timeout: 10))
        wait("What was added is marked") { self.words.contains("Nobody said a word.") }
        XCTAssertTrue(window.checkBoxes["Show changes"].firstMatch.isEnabled)
    }

    func testPictures() {
        for look in ["light", "dark"] {
            launch("versions pictures", ["RehearsalSample": "versions", "RehearsalLook": look])
            lookBack()
            wait("The older text is there") { self.words.contains("wet to the knee") }
            keep("versions-\(look)")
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
        XCTAssertTrue(status("mostly rewritten").waitForExistence(timeout: 10))
        keep("versions-rewritten")
        app.terminate()
        launch("versions none", ["RehearsalLook": "light"])
        lookBack()
        XCTAssertTrue(status("No versions yet").waitForExistence(timeout: 10))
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
}
