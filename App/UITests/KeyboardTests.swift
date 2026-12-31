import XCTest

/// Whatever is closed, the author writes on where they were: the next letter goes to the same place, and none is lost.
final class KeyboardTests: AppTestCase {
    private var window: XCUIElement { app.windows.firstMatch }
    private var wordCount: XCUIElement { window.buttons["WordCount"].firstMatch }
    /// A plain number, and the box that opens with a click on it.
    private var target: XCUIElement { app.popovers.buttons["Target for this chapter"].firstMatch }
    private var targetBox: XCUIElement { app.popovers.textFields["Target for this chapter"].firstMatch }
    private var history: XCUIElement { app.popovers.outlines["WritingHistory"].firstMatch }
    private var bold: XCUIElement { app.popovers.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Bold")).firstMatch }
    private var note: XCUIElement { window.textViews.matching(NSPredicate(format: "label BEGINSWITH %@", "In my head")).firstMatch }
    private var lastPlaces: XCUIElement { window.buttons["Back to In my head"].firstMatch }
    private var field: XCUIElement { window.searchFields["FindField"].firstMatch }
    private var list: XCUIElement { window.descendants(matching: .any)["FindList"].firstMatch }
    private var done: XCUIElement { window.buttons["Done"].firstMatch }
    private var doneInToolbar: XCUIElement { window.toolbars.buttons["Done"].firstMatch }

    private func escape() { app.typeKey(.escape, modifierFlags: []) }
    private func toggleInspector() { app.typeKey("i", modifierFlags: [.command, .option]) }
    private func writeNote() { app.typeKey(.rightArrow, modifierFlags: [.command, .option]) }
    /// Where a click changes nothing by itself.
    private func clickOutside() { window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01)).click() }
    /// Words that are nowhere, so that the search leads nowhere.
    private func search(everywhere: Bool) {
        app.typeKey("f", modifierFlags: everywhere ? [.command, .shift] : .command)
        assertComes(field, "The search")
        app.typeText("qqq")
    }
    private func setTarget(_ words: String) {
        wordCount.click()
        assertComes(target, "The word count")
        XCTAssertFalse(targetBox.exists, "A box is there before anybody asked for one")
        target.click()
        assertComes(targetBox, "The box for the target")
        app.typeKey("a", modifierFlags: .command)
        if words.isEmpty { app.typeKey(.delete, modifierFlags: []) } else { app.typeText(words) }
    }

    /// Opens and closes one thing after the other, and types a letter right after each, with the caret in the middle.
    private func check(_ cases: [(name: String, open: () -> Void, close: () -> Void)], line: UInt = #line) {
        var written = ""
        for (one, letter) in zip(cases, "abcdefghijklmnopqrstuvwxyz") {
            XCTContext.runActivity(named: one.name) { _ in
                one.open()
                one.close()
                app.typeText(String(letter))
                written.append(letter)
                let expected = "One \(written)two.\n"
                wait("After closing: \(one.name). There is \(text)", { self.text == expected }, line: line)
            }
        }
    }

    private func start(_ folder: String) {
        launch(folder, ["RehearsalLook": "light"])
        app.typeText("One two.")
        for _ in 0..<4 { app.typeKey(.leftArrow, modifierFlags: []) }
    }

    func testAfterPopoversAndSheets() {
        start("keyboard popovers")
        check([
            ("the word count, with Escape", { self.wordCount.click(); self.assertComes(self.target, "The word count") }, escape),
            ("the word count, while a target is typed", { self.setTarget("900") }, escape),
            ("the word count, after Return in a target", { self.setTarget("2000\r") }, escape),
            ("the word count, after a target was emptied", {
                self.setTarget("")
                self.app.typeKey(.return, modifierFlags: [])
            }, escape),
            ("the word count, after Return and with a click outside", { self.setTarget("3000\r") }, clickOutside),
            ("the writing history, with Escape", { self.choose("View", "Writing history"); self.assertComes(self.history, "The history") }, escape),
            ("the writing history, with a click outside", {
                self.choose("View", "Writing history")
                self.assertComes(self.history, "The history")
            }, clickOutside),
            ("the text styles, with Escape", { self.window.toolbars.buttons["Text styles"].firstMatch.click(); self.assertComes(self.bold, "The styles") }, escape),
            ("the text styles, with a click outside", {
                self.window.toolbars.buttons["Text styles"].firstMatch.click()
                self.assertComes(self.bold, "The styles")
            }, clickOutside),
            ("the labels, with Done", { self.choose("Section", "Label", "Edit labels…") }, {
                let button = self.window.sheets.firstMatch.buttons["Done"].firstMatch
                self.assertComes(button, "The labels")
                button.click()
            }),
        ])
    }

    /// A panel that fades out is closed. Every press counts, also one that comes right after another.
    func testPressingAButtonTwiceInQuickSuccession() {
        start("keyboard twice")
        /// Long enough for a panel to come back that shouldn't, or to go.
        func settle() { Thread.sleep(forTimeInterval: 0.8) }
        var written = ""
        func write(_ letter: String, _ after: String) {
            app.typeText(letter)
            written += letter
            wait("After \(after). There is \(text)") { self.text == "One \(written)two.\n" }
        }
        let styles = window.toolbars.buttons["Text styles"].firstMatch
        for (name, button, inside) in [("the word count", wordCount, target), ("the text styles", styles, bold)] {
            XCTContext.runActivity(named: name) { _ in
                button.click()
                assertComes(inside, name)
                button.click()
                assertGoes(inside, name)
                settle()
                XCTAssertFalse(inside.exists, "The click that closed \(name) opened it again")
                write("a", "a click on the button of \(name)")
                button.doubleClick()
                settle()
                XCTAssertFalse(inside.exists, "The second press didn't close \(name)")
                button.click()
                assertComes(inside, name)
                button.doubleClick()
                settle()
                XCTAssertTrue(inside.exists, "The second press didn't open \(name) again")
                escape()
                button.click()
                assertComes(inside, "\(name), right after Escape")
                settle()
                XCTAssertTrue(inside.exists, "The end of the first one took the second along: \(name)")
                escape()
                write("b", "Escape in \(name), opened for the second time")
            }
        }
        choose("View", "Writing history")
        assertComes(history, "The history")
        escape()
        choose("View", "Word count")
        assertComes(target, "The word count, right after the history")
        // Its button closes it, whatever it shows.
        choose("View", "Writing history")
        assertComes(history, "The history, in the place of the counts")
        wordCount.click()
        assertGoes(history, "The history")
        write("c", "the history")
    }

    func testAfterBarsAndPanels() {
        start("keyboard panels")
        check([
            ("the find bar, with Escape", { self.search(everywhere: false) }, escape),
            ("the find bar, with Done", { self.search(everywhere: false) }, { self.done.click() }),
            ("the list of a search, with Escape", { self.search(everywhere: true) }, escape),
            ("the list of a search, with Done", { self.search(everywhere: true) }, { self.done.click() }),
            ("the sidebar", { self.app.typeKey(.leftArrow, modifierFlags: [.command, .option]) }, { self.app.typeKey("s", modifierFlags: [.command, .control]) }),
            ("the note, with Escape", { self.writeNote(); self.assertComes(self.note, "The note") }, escape),
            ("the note, with its command", { self.writeNote() }, toggleInspector),
            ("the note, with its button", { self.writeNote(); self.assertComes(self.note, "The note") }, {
                self.window.toolbars.buttons["Inspector"].firstMatch.click()
            }),
            ("the last places, with Escape", { self.choose("View", "Where was I?"); self.assertComes(self.lastPlaces, "The last places") }, escape),
            ("the last places, with their button", { self.choose("View", "Where was I?") }, { self.lastPlaces.click() }),
            ("the last places, with the panel", { self.choose("View", "Where was I?"); self.assertComes(self.lastPlaces, "The last places") }, toggleInspector),
            ("older versions, with Done", { self.app.typeKey("v", modifierFlags: [.command, .control]) }, {
                self.assertComes(self.doneInToolbar, "The older versions")
                self.doneInToolbar.click()
            }),
            ("older versions, with Escape", {
                self.app.typeKey("v", modifierFlags: [.command, .control])
                self.assertComes(self.doneInToolbar, "The older versions")
            }, escape),
        ])
    }

    /// A field selects all its words when it gets the keyboard, and the next letter would replace them.
    func testATitleKeepsItsCaretAndItsWords() {
        launch("keyboard title", ["RehearsalSample": "novel", "RehearsalLook": "light"])
        let title = window.textFields.matching(NSPredicate(format: "value == %@", "The crossing")).firstMatch
        assertComes(title, "The title")
        let heading = title.label
        func value() -> String { window.textFields.matching(NSPredicate(format: "label == %@", heading)).firstMatch.value as? String ?? "" }
        title.click()
        app.typeKey(.leftArrow, modifierFlags: .command)
        for _ in 0..<4 { app.typeKey(.rightArrow, modifierFlags: []) }
        setTarget("2000")
        escape()
        app.typeText("a")
        wait("After the word count: \(value())") { value() == "The acrossing" }
        choose("View", "Writing history")
        Thread.sleep(forTimeInterval: 0.6)
        escape()
        app.typeText("b")
        wait("After the history: \(value())") { value() == "The abcrossing" }
        search(everywhere: false)
        escape()
        app.typeText("c")
        wait("After a search: \(value())") { value() == "The abccrossing" }
    }

    /// The note is a place to write as well, so closing something else leads back to it.
    func testTheNoteGetsTheKeyboardBack() {
        launch("keyboard note", ["RehearsalSample": "novel", "RehearsalLook": "light", "RehearsalSize": "1300x760"])
        writeNote()
        assertComes(note, "The note")
        app.typeText("Low")
        setTarget("2000\r")
        escape()
        app.typeText(" water")
        wait("After the word count") { self.note.value as? String == "Low water" }
        app.typeKey("v", modifierFlags: [.command, .control])
        assertComes(doneInToolbar, "The older versions")
        doneInToolbar.click()
        app.typeText(", then")
        wait("After older versions") { self.note.value as? String == "Low water, then" }
    }

    /// Where there is no room for both, a search takes the place of the note for a while.
    func testTheNoteGetsTheKeyboardBackAfterASearchInItsPlace() {
        launch("keyboard borrowed", ["RehearsalSample": "novel", "RehearsalLook": "light", "RehearsalSize": "760x640"])
        writeNote()
        assertComes(note, "The note")
        app.typeText("Low")
        search(everywhere: true)
        assertGoes(note, "The note")
        escape()
        assertComes(note, "The note, after the search")
        app.typeText(" water")
        wait("The letters are in the note") { self.note.value as? String == "Low water" }
        choose("View", "Where was I?")
        assertComes(lastPlaces, "The last places")
        escape()
        app.typeText(", then")
        wait("They are after the last places too") { self.note.value as? String == "Low water, then" }
        // What the author does on the page counts, also after the keyboard only ended up there.
        toggleInspector()
        assertGoes(note, "The note")
        app.typeText("Here ")
        toggleInspector()
        assertComes(note, "The note")
        // The count is in the sidebar, which comes first and takes the place of the note.
        choose("View", "Word count")
        assertComes(target, "The word count, once the sidebar is there")
        assertGoes(note, "The note")
        escape()
        app.typeText("now ")
        wait("The letters are on the page") { self.text.contains("Here now ") }
    }
}
