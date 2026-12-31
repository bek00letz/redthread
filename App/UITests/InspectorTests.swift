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

    private func showList() { choose("View", "Where was I?") }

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
        assertGoes(bar, "The word about the last time, which has done its job")
        XCTAssertEqual(list.tableRows.count, 3)
        // Down and Return: looked at first, then written in.
        app.typeKey(.downArrow, modifierFlags: [])
        app.typeKey(.return, modifierFlags: [])
        app.typeText(" Ten.")
        wait("The caret is where the author stopped") { self.text.contains("came to a different number. Ten.") }
        XCTAssertTrue(list.exists, "The author may want to see another one")
        list.tableRows.element(boundBy: 2).staticTexts.firstMatch.click()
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
        showList()
        assertComes(list, "The last scenes, from the menu")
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
        showList()
        assertComes(list, "The last scenes, from the menu")
        app.typeKey(.escape, modifierFlags: [])
        assertComes(note, "The note, after Escape")
    }

    func testABookNeverWrittenInHasNoLastTime() {
        launch("never", ["RehearsalSample": "novel"])
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(bar.exists)
        showList()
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
        // The list can be longer than the window, and scrolls. It is never wider.
        XCTAssertTrue(list.frame.minX >= window.frame.minX - 2 && list.frame.maxX <= window.frame.maxX + 2, "\(list.frame) in \(window.frame)")
        for _ in 0..<2 { app.typeKey(.downArrow, modifierFlags: []) }
        let last = list.tableRows.element(boundBy: 2).staticTexts.firstMatch
        wait("The last one can be reached") { self.window.frame.contains(last.frame) }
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

    /// The panel comes slowly here, so that a recording shows it on its way.
    func testThePanelOnItsWayInTheSmallestWindow() {
        launch("inspector moving", ["RehearsalSample": "novel", "RehearsalLook": "light", "RehearsalSize": "380x640", "RehearsalSlowly": "2"])
        let width = window.frame.width
        toggle()
        assertComes(note, "The note")
        XCTAssertEqual(window.frame.width, width, accuracy: 1, "The window grew")
        // Asked for while it still moves, it goes once it is there.
        toggle()
        assertGoes(note, "The note")
        XCTAssertEqual(window.frame.width, width, accuracy: 1, "The window kept what the panel took")
    }

    // MARK: Together with a search

    private var field: XCUIElement { window.searchFields["FindField"].firstMatch }
    private var found: XCUIElement { window.tables["Found in the project"].firstMatch }
    private func search(_ words: String, everywhere: Bool) {
        app.typeKey("f", modifierFlags: everywhere ? [.command, .shift] : .command)
        assertComes(field, "The search")
        app.typeText(words)
    }

    func testASearchLeavesThePanelsAsTheyWere() {
        launch("inspector search", ["RehearsalSample": "novel", "RehearsalLook": "light", "RehearsalSize": "380x640"])
        let width = window.frame.width
        toggle()
        assertComes(note, "The note")
        // The list needs the room, and gives it back.
        search("the", everywhere: true)
        assertComes(found, "The list")
        assertGoes(note, "The note")
        app.typeKey(.escape, modifierFlags: [])
        assertComes(note, "The note, once the search is over")
        // The panel takes the room of the list. Nobody could see the search any more, so it ends.
        search("the", everywhere: true)
        assertComes(found, "The list")
        toggle()
        assertComes(note, "The note, asked for during the search")
        assertGoes(found, "The list")
        // The bar is over a page that is as narrow as it can be.
        search("the", everywhere: false)
        let done = window.buttons["Done"].firstMatch
        assertComes(done, "The button that ends the search")
        XCTAssertTrue(window.frame.contains(done.frame) && done.frame.maxX <= note.frame.minX, "\(done.frame) beside \(note.frame)")
        XCTAssertEqual(window.frame.width, width, accuracy: 1, "The window grew")
        keep("inspector-narrow-find")
        // Escape in the note leads to the page and leaves the search alone.
        writeNote()
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(field.exists)
        app.typeText("Here. ")
        wait("The page has the keyboard") { self.text.contains("Here. ") }
    }

    func testUndoTakesBackWhatTheAuthorDidLast() {
        launch("inspector undo", ["RehearsalSample": "tides", "RehearsalLook": "light", "RehearsalSize": "1300x760"])
        func undoTitle() -> String {
            app.menuBars.menuBarItems["Edit"].click()
            let title = app.menuBars.menuItems.matching(NSPredicate(format: "title BEGINSWITH %@", "Undo")).firstMatch.title
            app.typeKey(.escape, modifierFlags: [])
            return title
        }
        writeNote()
        assertComes(note, "The note")
        app.typeText("Low water")
        wait("The note has it") { self.noteText == "Low water" }
        XCTAssertEqual(undoTitle(), "Undo note")
        // In a field, Undo is only about the field.
        search("tide", everywhere: false)
        app.typeKey("z", modifierFlags: .command)
        app.typeKey("z", modifierFlags: .command)
        XCTAssertEqual(noteText, "Low water", "Undo in the field changed the note")
    }

    func testOlderVersionsAndBackWithThePanelOpen() {
        launch("inspector versions", ["RehearsalSample": "novel", "RehearsalLook": "light", "RehearsalSize": "760x640"])
        toggle()
        assertComes(note, "The note")
        // The search is still on its way out when the page goes.
        search("the", everywhere: true)
        assertComes(found, "The list")
        app.typeKey("v", modifierFlags: [.command, .control])
        let done = window.toolbars.buttons["Done"].firstMatch
        assertComes(done, "The older versions")
        done.click()
        assertComes(note, "The note, as it was before the search")
        XCTAssertFalse(found.exists)
        toggle()
        assertGoes(note, "The note")
        assertComes(app.outlines.firstMatch, "The sidebar, which has room again")
    }

    // MARK: Together with the writing history

    func testAChapterFromTheHistoryWhileThePanelIsOpen() {
        launch("inspector history", ["RehearsalSample": "history", "RehearsalLook": "light", "RehearsalSize": "1300x760"])
        showList()
        assertComes(list, "The last scenes")
        // The count is below the list of a search, so that goes first.
        search("the", everywhere: true)
        assertComes(found, "What was found")
        choose("View", "Writing history")
        let history = app.popovers.outlines["WritingHistory"].firstMatch
        assertComes(history, "The writing history")
        assertGoes(found, "What was found")
        keepScreen("inspector-with-history")
        XCTAssertTrue(window.toolbars.buttons["Sidebar"].firstMatch.isEnabled, "An open popover switched the button off")
        func row(_ start: String) -> XCUIElement {
            history.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
        }
        row("Yesterday").click()
        assertComes(row("Chapter 4"), "The chapter")
        row("Chapter 4").click()
        assertGoes(history, "The history")
        XCTAssertTrue(list.exists, "The last scenes stay until the author leaves them")
        app.typeText("Here. ")
        wait("The page has the keyboard") { self.text.contains("Here. ") && self.text.contains("bells") }
        back.click()
        assertComes(note, "The note")
        XCTAssertTrue(note.label.contains("In my head"))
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
        keep("coming-back-\(name)")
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
