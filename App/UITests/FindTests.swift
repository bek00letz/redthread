import AppKit
import XCTest

/// Finding and replacing, in one chapter and in the whole project.
final class FindTests: AppTestCase {
    private var window: XCUIElement { app.windows.firstMatch }
    private var field: XCUIElement { window.searchFields["FindField"].firstMatch }
    private var replacement: XCUIElement { window.textFields["ReplaceField"].firstMatch }
    private var status: String { window.staticTexts["FindStatus"].firstMatch.value as? String ?? "" }
    private var rows: XCUIElementQuery { window.tables["Found in the project"].checkBoxes }

    private func start(_ more: [String: String] = [:]) {
        launch("find", ["RehearsalSample": "tides", "RehearsalLook": "light"].merging(more) { $1 })
        wait("The writing is there") { self.text.contains("Tide first") }
    }

    private func findHere(_ words: String) {
        app.typeKey("f", modifierFlags: .command)
        assertComes(field, "The bar")
        app.typeText(words)
    }

    private func findEverywhere(_ words: String) {
        app.typeKey("f", modifierFlags: [.command, .shift])
        assertComes(field, "The list")
        app.typeText(words)
    }

    func testFindingInTheChapterWithTheKeyboard() {
        start()
        findHere("tide")
        wait("The first of eight") { self.status.hasSuffix("1 of 8") }
        keep("find-bar")
        app.typeKey(.return, modifierFlags: [])
        wait("The second") { self.status.hasSuffix("2 of 8") }
        app.typeKey("g", modifierFlags: .command)
        wait("The third") { self.status.hasSuffix("3 of 8") }
        app.typeKey("g", modifierFlags: [.command, .shift])
        wait("Back at the second") { self.status.hasSuffix("2 of 8") }
        app.typeKey(.escape, modifierFlags: [])
        assertGoes(field, "The bar")
        // The words are selected, so typing goes on there. This one is half italic.
        app.typeText("moon")
        XCTAssertTrue(text.contains("told that the moon would wait"), text)
        app.typeKey("z", modifierFlags: .command)
        wait("As before") { self.text.contains("told that the tide would wait") }
    }

    func testReplacingInTheChapter() {
        start()
        let before = text
        app.typeKey("f", modifierFlags: [.command, .option])
        assertComes(field, "The bar")
        app.typeText("tide")
        wait("The first of eight") { self.status.hasSuffix("1 of 8") }
        assertComes(replacement, "The field for the new words")
        replacement.click()
        app.typeText("wave")
        wait("What becomes of it is said") {
            (self.window.staticTexts["ReplacePreview"].firstMatch.value as? String ?? "").contains("“Tide” becomes “Wave”")
        }
        keep("replace-bar")
        window.buttons["Replace"].firstMatch.click()
        wait("Only the first is another word") { self.text.hasPrefix("Wave first") && self.text.contains("the tide would wait") }
        window.buttons["Replace all"].firstMatch.click()
        wait("None is left on the page") { !self.text.lowercased().contains("tide") && self.text.contains("HIGH WAVE") }
        app.typeKey("z", modifierFlags: .command)
        wait("One undo for all of them") { self.text.contains("HIGH TIDE") && self.text.hasPrefix("Wave first") }
        app.typeKey("z", modifierFlags: .command)
        wait("And one for the first") { self.text == before }
    }

    func testFindingAndReplacingInTheProject() {
        start()
        let before = text
        findEverywhere("tide")
        wait("All of them") { self.status == "14 found" }
        XCTAssertFalse(app.outlines.firstMatch.exists, "The chapters are away")
        keep("find-list")
        // Through the list while the keyboard stays in the field, to another chapter and to its title.
        // The first press goes to the first place in the chapter on the page, which is the second of all.
        for _ in 0..<10 { app.typeKey(.downArrow, modifierFlags: []) }
        wait("The other chapter is on the page") { self.status == "11 of 14" && self.text.contains("the tidewater") }
        keep("find-list-title")
        window.descendants(matching: .any)["ReplaceSwitch"].firstMatch.click()
        assertComes(replacement, "The field for the new words")
        replacement.click()
        app.typeText("wave")
        assertComes(window.buttons["Replace 14"].firstMatch, "The button that says how many")
        wait("Every row has a mark") { self.rows.count > 4 }
        keep("replace-list")
        // The first is the chapter, the second its only sentence.
        rows.element(boundBy: 1).click()
        assertComes(window.buttons["Replace 13"].firstMatch, "One less")
        keep("replace-list-one-left-out")
        window.buttons["Replace 13"].firstMatch.click()
        wait("Only what was left out is found") { self.status.hasSuffix("1 found") || self.status == "1 of 1" }
        assertComes(window.staticTexts.matching(NSPredicate(format: "value CONTAINS %@", "13 places were replaced")).firstMatch, "The word that it is done")
        keep("replaced-in-the-project")
        app.typeKey("z", modifierFlags: .command)
        wait("One undo for all") { self.status.contains("14") }
        window.buttons["Done"].firstMatch.click()
        assertComes(app.outlines.firstMatch, "The chapters")
        app.outlines.staticTexts["The crossing"].firstMatch.click()
        wait("Exactly as before") { self.text == before }
        // Nothing of this was writing.
        window.buttons["WordCount"].firstMatch.click()
        assertComes(app.popovers.buttons["Today, 0 written"].firstMatch, "No written words")
    }

    /// An empty field decides nothing. Taking the words out is asked for, shown, and then done.
    func testRemovingInTheProject() {
        start()
        let before = text
        app.typeKey("f", modifierFlags: [.command, .shift])
        assertComes(field, "The list")
        app.typeText("tide")
        wait("All of them") { self.status == "14 found" }
        window.descendants(matching: .any)["ReplaceSwitch"].firstMatch.click()
        assertComes(replacement, "The field for the new words")
        let button = window.buttons["ReplaceTicked"].firstMatch
        assertComes(button, "The button")
        XCTAssertFalse(button.isEnabled, "Nothing is decided yet")
        XCTAssertEqual(button.title, "Replace")
        keep("replace-list-undecided")
        window.checkBoxes["RemoveWords"].firstMatch.click()
        assertComes(window.buttons["Remove 14"].firstMatch, "The button that says what it does")
        keep("remove-list")
        window.buttons["Remove 14"].firstMatch.click()
        wait("None is left") { !self.text.lowercased().contains("tide") }
        assertComes(window.staticTexts.matching(NSPredicate(format: "value CONTAINS %@", "14 places were removed")).firstMatch, "The word that it is done")
        app.typeKey("z", modifierFlags: .command)
        wait("One undo") { self.text == before }
    }

    /// While the keyboard is in a field, Undo is about the words in it. The book could change out of sight.
    func testUndoInAFieldLeavesTheBookAlone() {
        start()
        page.click()
        app.typeKey(.upArrow, modifierFlags: .command)
        app.typeText("Spring tide. ")
        let before = text
        findHere("tyde")
        wait("Nothing yet") { self.status == "Nothing found" }
        app.menuBars.menuBarItems["Edit"].click()
        assertComes(app.menuBars.menuItems["Undo typing"].firstMatch, "What Undo is about")
        app.typeKey(.escape, modifierFlags: [])
        for _ in 0..<3 { app.typeKey("z", modifierFlags: .command) }
        wait("The field is empty again") { (self.field.value as? String ?? "").isEmpty }
        XCTAssertEqual(text, before, "The book stays as it was")
        app.typeText("tide")
        wait("Found") { self.status.contains("9") }
        window.descendants(matching: .any)["ReplaceSwitch"].firstMatch.click()
        assertComes(replacement, "The field for the new words")
        replacement.click()
        app.typeText("wave")
        window.buttons["Replace all"].firstMatch.click()
        wait("None is left") { !self.text.lowercased().contains("tide") }
        // The keyboard goes to the other field, and Undo still takes back what was done last.
        field.click()
        app.menuBars.menuBarItems["Edit"].click()
        assertComes(app.menuBars.menuItems["Undo replace 9"].firstMatch, "What Undo is about")
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey("z", modifierFlags: .command)
        wait("The replacement is taken back") { self.text == before }
        app.typeKey("z", modifierFlags: .command)
        XCTAssertEqual(text, before, "And nothing before it")
    }

    /// The list follows what is written on the page beside it.
    func testWritingWhileTheListIsOpen() {
        start()
        findEverywhere("tide")
        wait("All of them") { self.status.contains("14") }
        page.click()
        app.typeKey(.upArrow, modifierFlags: .command)
        app.typeText("Spring tide. ")
        wait("One more") { self.status.contains("15") }
        app.typeKey("z", modifierFlags: .command)
        wait("One less") { self.status.contains("14") }
    }

    func testPictures() {
        for look in ["light", "dark"] {
            start(["RehearsalLook": look])
            findHere("tide")
            wait("Found") { self.status.contains("8") }
            keep("find-bar-\(look)")
            app.typeKey(.escape, modifierFlags: [])
            findEverywhere("tide")
            wait("Found") { self.status.contains("14") }
            app.typeKey(.downArrow, modifierFlags: [])
            app.typeKey(.downArrow, modifierFlags: [])
            keep("find-list-\(look)")
            assertReadable(window.staticTexts["FindStatus"].firstMatch, "The count, \(look),")
            app.typeText("submarine")
            assertComes(window.staticTexts["NothingFound"].firstMatch, "The word that there is nothing")
            keep("find-nothing-\(look)")
            app.terminate()
        }
        start(["TextSize": "31"])
        findHere("tide")
        wait("Found") { self.status.contains("8") }
        keep("find-bar-large")
    }

    func testANarrowWindow() {
        start(["RehearsalSize": "380x640"])
        app.typeKey("f", modifierFlags: [.command, .option])
        assertComes(field, "The bar")
        app.typeText("tide")
        wait("Found") { self.status.contains("8") }
        for button in ["Replace", "Replace all", "Done"] {
            let frame = window.buttons[button].firstMatch.frame
            XCTAssertTrue(window.frame.contains(frame), "\(button) \(frame) in \(window.frame)")
        }
        keep("find-bar-narrow")
        app.typeKey("f", modifierFlags: [.command, .shift])
        wait("The whole project") { self.status.contains("14") }
        wait("The window is as narrow as before") { abs(self.window.frame.width - 380) < 1 }
        let button = window.buttons["ReplaceTicked"].firstMatch.frame
        XCTAssertTrue(window.frame.contains(button), "\(button) in \(window.frame)")
        keep("find-list-narrow")
        app.typeKey(.escape, modifierFlags: [])
        assertGoes(field, "The list")
        wait("And still is") { abs(self.window.frame.width - 380) < 1 }
        keep("find-narrow-closed")
    }

    func testAccessibility() throws {
        start()
        app.typeKey("f", modifierFlags: [.command, .option])
        assertComes(field, "The bar")
        app.typeText("tide")
        wait("Found") { self.status.contains("8") }
        try audit()
        app.typeKey("f", modifierFlags: [.command, .shift])
        wait("The whole project") { self.status.contains("14") }
        try audit()
    }

    private func audit() throws {
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .parentChild, .action]) { issue in
            print("AUDIT \(issue.auditType) \(issue.compactDescription) \(issue.element?.debugDescription.prefix(200) ?? "")")
            guard let element = issue.element else { return true }
            return [.window, .menuBar, .menuBarItem, .toolbar, .scrollBar, .splitter, .group, .table].contains(element.elementType)
        }
    }

    func testPicturesWithMoreContrast() throws {
        try XCTSkipUnless(NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast, "Increase contrast is off")
        for look in ["light", "dark"] {
            start(["RehearsalLook": look])
            findEverywhere("tide")
            wait("Found") { self.status.contains("14") }
            app.typeKey(.downArrow, modifierFlags: [])
            app.typeKey(.downArrow, modifierFlags: [])
            keep("find-contrast-\(look)")
            app.terminate()
        }
    }
}
