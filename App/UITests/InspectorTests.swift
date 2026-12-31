import AppKit
import XCTest

/// What the author has in their head, and finding back after a while. Every word is invented.
final class InspectorTests: AppTestCase {
    private var window: XCUIElement { app.windows.firstMatch }
    private var button: XCUIElement { window.toolbars.buttons["Inspector"].firstMatch }
    private var note: XCUIElement {
        window.textViews.matching(NSPredicate(format: "label BEGINSWITH %@", "In my head")).firstMatch
    }
    private var noteText: String { note.value as? String ?? "" }
    private var list: XCUIElement { window.tables["Where was I?"].firstMatch }
    private var bar: XCUIElement { window.staticTexts.matching(NSPredicate(format: "value BEGINSWITH %@", "You last wrote here on")).firstMatch }
    private var ask: XCUIElement { window.buttons["Where was I?"].firstMatch }
    private var back: XCUIElement { window.buttons["Back to In my head"].firstMatch }

    private func toggle() { app.typeKey("i", modifierFlags: [.command, .option]) }
    private func writeNote() { app.typeKey(.rightArrow, modifierFlags: [.command, .option]) }

    // MARK: In my head

    func testANoteStaysWithItsScene() {
        launch("note")
        app.typeText("The tide went out.")
        XCTAssertFalse(note.exists, "The panel is closed at first")
        toggle()
        assertComes(note, "The note")
        app.typeText(" Nobody spoke.")
        XCTAssertEqual(text, "The tide went out. Nobody spoke.\n", "Opening the panel took the keyboard from the page")
        writeNote()
        app.typeText("She is lying")
        wait("The note has it") { self.noteText == "She is lying" }
        // Back to the page, and on to another scene.
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey("n", modifierFlags: [.command, .option])
        app.typeText("Morning.")
        wait("The new scene has a note of its own") { self.noteText.isEmpty }
        writeNote()
        app.typeText("Too bright")
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey(.upArrow, modifierFlags: .command)
        wait("The first scene has its note") { self.noteText == "She is lying" }
        XCTAssertEqual(text, "The tide went out. Nobody spoke.\nMorning.\n", "A note got into the book")
        // The last thing written was the other note, so Undo goes there.
        app.typeKey("z", modifierFlags: .command)
        wait("Undo leads to the other scene") { self.note.label.contains("Scene 2") && self.noteText.isEmpty }
        app.typeKey("z", modifierFlags: [.command, .shift])
        wait("It is back") { self.noteText == "Too bright" }
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))

        launch("note", fresh: false)
        assertComes(note, "The panel, which was open")
        app.typeKey(.upArrow, modifierFlags: .command)
        wait("The note was kept") { self.noteText == "She is lying" }
        toggle()
        assertGoes(note, "The note")
        app.typeText("Then. ")
        XCTAssertTrue(text.hasPrefix("Then. "), "The page has the keyboard")
    }

    func testHidingThePanelGivesTheKeyboardBack() {
        launch("note focus", ["RehearsalSample": "novel"])
        writeNote()
        assertComes(note, "The note")
        app.typeText("A thought")
        wait("The note has it") { self.noteText == "A thought" }
        button.click()
        assertGoes(note, "The note")
        app.typeText("Here. ")
        XCTAssertTrue(text.contains("Here. "))
    }

    // MARK: Where was I?

    func testComingBackAfterAWhile() {
        launch("away", ["RehearsalSample": "away"])
        assertComes(bar, "The word about the last time")
        XCTAssertFalse(list.exists, "It opened by itself")
        ask.click()
        assertComes(list, "The last scenes")
        XCTAssertEqual(list.tableRows.count, 3)
        // Down and Return: looked at first, then written in.
        app.typeKey(.downArrow, modifierFlags: [])
        app.typeKey(.return, modifierFlags: [])
        app.typeText(" Ten.")
        wait("The caret is where the author stopped") { self.text.contains("came to a different number. Ten.") }
        assertGoes(bar, "The word about the last time")
        XCTAssertTrue(list.exists, "The author may want to see another one")
        list.tableRows.element(boundBy: 2).click()
        wait("Another chapter is there") { self.text.contains("who oiled them.") }
        app.typeText(" Nobody.")
        wait("A click leads to the end of what was written") { self.text.contains("who oiled them. Nobody.") }
        back.click()
        assertComes(note, "The note")
        wait("It is the note of this scene") { self.noteText.hasPrefix("They ring for the ferry") }
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
        launch("away", fresh: false)
        assertComes(note, "The panel")
        XCTAssertFalse(bar.exists, "They have written since")
    }

    func testSendingTheWordAwayIsForGood() {
        launch("away closed", ["RehearsalSample": "away"])
        assertComes(bar, "The word about the last time")
        window.buttons["Dismiss"].firstMatch.click()
        assertGoes(bar, "The word about the last time")
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
        launch("away closed", fresh: false)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(bar.exists, "It came back for the same absence")
        app.menuBars.menuBarItems["View"].click()
        app.menuBars.menuItems["Where was I?"].firstMatch.click()
        assertComes(list, "The last scenes, from the menu")
        app.typeKey(.escape, modifierFlags: [])
        assertComes(note, "The note, after Escape")
    }

    func testABookNeverWrittenInHasNoLastTime() {
        launch("never", ["RehearsalSample": "novel"])
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(bar.exists)
        app.menuBars.menuBarItems["View"].click()
        app.menuBars.menuItems["Where was I?"].firstMatch.click()
        assertComes(window.staticTexts["Nothing here yet. The scenes you work on will show up here."].firstMatch, "What will be here")
        keep("where-was-i-empty")
    }

    // MARK: Room

    func testTheSmallestWindow() {
        launch("away narrow", ["RehearsalSample": "away", "RehearsalLook": "light", "RehearsalSize": "380x640"])
        assertComes(bar, "The word about the last time")
        let width = window.frame.width
        keep("inspector-narrow-closed")
        ask.click()
        assertComes(list, "The last scenes")
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertEqual(window.frame.width, width, accuracy: 1, "The window grew")
        XCTAssertTrue(window.frame.insetBy(dx: -1, dy: -1).contains(list.frame), "\(list.frame) in \(window.frame)")
        keep("inspector-narrow-where-was-i")
        back.click()
        assertComes(note, "The note")
        keep("inspector-narrow-note")
        for name in ["Text styles", "New scene", "Add", "Inspector"] {
            let button = window.toolbars.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            XCTAssertTrue(button.exists && window.frame.contains(button.frame), "\(name) is not in the toolbar")
        }
        // There is room for one of them beside the page.
        app.typeKey("s", modifierFlags: [.command, .control])
        assertGoes(note, "The note")
        assertComes(app.outlines.firstMatch, "The sidebar")
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertEqual(window.frame.width, width, accuracy: 1, "The window grew")
        keep("inspector-narrow-sidebar")
        // With room for both, both are there. See Rehearsal for these keys.
        app.typeKey("9", modifierFlags: [.control, .option, .command])
        assertComes(note, "The note, with room again")
        XCTAssertTrue(app.outlines.firstMatch.exists)
    }

    // MARK: For everyone

    func testAccessibility() throws {
        launch("inspector audit", ["RehearsalSample": "away"])
        toggle()
        assertComes(note, "The note")
        try audit()
        ask.click()
        assertComes(list, "The last scenes")
        try audit()
    }

    private func audit() throws {
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .parentChild, .action]) { issue in
            print("AUDIT \(issue.auditType) \(issue.compactDescription) \(issue.element?.debugDescription.prefix(200) ?? "")")
            guard let element = issue.element else { return true }
            return [.window, .menuBar, .menuBarItem, .toolbar, .scrollBar, .splitter, .group, .splitGroup, .table].contains(element.elementType)
        }
    }

    private func pictures(_ name: String, _ more: [String: String]) {
        launch("inspector \(name)", ["RehearsalSample": "away"].merging(more) { $1 })
        assertComes(bar, "The word about the last time")
        toggle()
        assertComes(note, "The note")
        keep("inspector-empty-\(name)")
        ask.click()
        assertComes(list, "The last scenes")
        app.typeKey(.downArrow, modifierFlags: [])
        app.typeKey(.upArrow, modifierFlags: [])
        keep("where-was-i-\(name)")
        app.typeKey(.escape, modifierFlags: [])
        assertComes(note, "The note")
        keep("inspector-note-\(name)")
        app.terminate()
    }

    func testPictures() {
        for look in ["light", "dark"] { pictures(look, ["RehearsalLook": look]) }
        pictures("large", ["RehearsalLook": "light", "TextSize": "31"])
        pictures("wide", ["RehearsalLook": "light", "RehearsalSize": "1800x950"])
    }

    func testPicturesWithMoreContrast() throws {
        try XCTSkipUnless(NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast, "Increase contrast is off")
        for look in ["light", "dark"] { pictures("contrast-\(look)", ["RehearsalLook": look]) }
    }
}
