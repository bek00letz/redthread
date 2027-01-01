import AppKit
import XCTest

/// The real, sandboxed app, used the way a person does. Every word is invented.
@MainActor
final class WindowTests: AppTestCase {
    // MARK: Journeys

    func testFirstLaunchIsReadyToTypeAndEverythingIsBackAfterQuitting() {
        launch("first")
        keep("first-launch")
        app.typeText("The tide went out.\rNobody said a word.")
        XCTAssertEqual(text, "The tide went out.\nNobody said a word.\n")
        app.typeKey("n", modifierFlags: [.command, .shift])
        app.typeText("A second chapter.")
        XCTAssertEqual(text, "A second chapter.\n")
        app.typeKey("n", modifierFlags: [.command, .option])
        app.typeText("Another scene.")
        app.typeKey("q", modifierFlags: .command)
        // Quitting asks nothing.
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))

        launch("first", fresh: false)
        XCTAssertEqual(text, "A second chapter.\nAnother scene.\n")
        // The caret is where it was, without a click.
        app.typeText(" More.")
        XCTAssertEqual(text, "A second chapter.\nAnother scene. More.\n")
        app.typeKey("z", modifierFlags: .command)
        XCTAssertEqual(text, "A second chapter.\nAnother scene.\n")
        app.outlines.staticTexts["Chapter 1"].firstMatch.click()
        XCTAssertEqual(text, "The tide went out.\nNobody said a word.\n")
        // After choosing a chapter with a click, typing goes on in its text.
        Thread.sleep(forTimeInterval: 0.3)
        app.typeText("Then ")
        wait("The page has the keyboard") { self.text.contains("Then ") }
    }

    /// Hiding the sidebar is a choice, and kept. Nothing else that happened in an earlier window hides it.
    func testTheSidebarIsThereUnlessItWasSentAway() {
        func quit() {
            app.typeKey("q", modifierFlags: .command)
            XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
        }
        launch("sidebar kept")
        let list = app.outlines.firstMatch
        assertComes(list, "The sidebar of a first launch")
        app.typeText("One two.")
        app.windows.firstMatch.toolbars.buttons["Sidebar"].firstMatch.click()
        assertGoes(list, "The sidebar")
        quit()
        launch("sidebar kept", fresh: false)
        XCTAssertFalse(list.waitForExistence(timeout: 2), "It is back although it was sent away")

        launch("sidebar first", ["RehearsalSize": "380x640"])
        app.typeText("One two.")
        // Everything that takes its place in a narrow window, or gives it for a moment.
        app.typeKey("i", modifierFlags: [.command, .option])
        app.typeKey("f", modifierFlags: [.command, .shift])
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey("s", modifierFlags: [.command, .control])
        assertComes(list, "The sidebar, asked for")
        app.typeKey("s", modifierFlags: [.command, .control])
        assertGoes(list, "The sidebar")
        quit()
        launch("sidebar first", fresh: false)
        assertComes(list, "The sidebar, where there is room")
    }

    /// The system's own panel, so the permission it gives is the one a person's choice gives.
    func testSavingWithTheRealPanelThenAgainInPlace() {
        launch("panel")
        app.typeText("Kept under a name.")
        app.typeKey("s", modifierFlags: .command)
        let sheet = app.windows.firstMatch.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))
        let name = "Tide \(Int(Date().timeIntervalSince1970))"
        let field = sheet.textFields.firstMatch
        field.click()
        field.typeKey("a", modifierFlags: .command)
        field.typeText(name)
        sheet.buttons["Save"].firstMatch.click()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 10))
        // The name as it was typed, without the extension.
        XCTAssertTrue(app.windows[name].waitForExistence(timeout: 10), "The title is \(app.windows.firstMatch.title)")
        // In place, twice, the way autosaving does it. This is where a sandbox could refuse.
        for round in 1...2 {
            page.click()
            app.typeKey(.downArrow, modifierFlags: .command)
            app.typeText(" Round \(round).")
            app.typeKey("s", modifierFlags: .command)
            Thread.sleep(forTimeInterval: 2)
            XCTAssertFalse(app.buttons["Try again"].exists)
            XCTAssertFalse(app.windows.firstMatch.sheets.firstMatch.exists)
        }
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
        launch("panel", fresh: false)
        XCTAssertEqual(app.windows.firstMatch.title, name)
        XCTAssertEqual(text, "Kept under a name. Round 1. Round 2.\n")
    }

    func testClosingAProjectWithoutANameAsks() {
        launch("closing")
        app.typeText("Not named yet.")
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(app.windows.firstMatch.sheets.firstMatch.waitForExistence(timeout: 10))
        keep("closing-without-a-name")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertEqual(text, "Not named yet.\n")
    }

    /// The app can't quit while a sheet is open. A project without a name still counts as unsaved after that.
    func testAfterAQuitThatWasRefusedClosingStillAsks() {
        launch("refused quit")
        app.typeText("Not named yet.")
        let sheet = app.windows.firstMatch.sheets.firstMatch
        app.typeKey("s", modifierFlags: .command)
        assertComes(sheet, "The save panel")
        app.typeKey("q", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertNotEqual(app.state, .notRunning)
        if sheet.exists { app.typeKey(.escape, modifierFlags: []) }
        assertGoes(sheet, "The save panel")
        XCTAssertEqual(text, "Not named yet.\n")
        app.typeText(" And more.")
        app.typeKey("w", modifierFlags: .command)
        assertComes(sheet, "The question whether to keep it")
        app.typeKey(.escape, modifierFlags: [])
        assertGoes(sheet, "The question")
        XCTAssertEqual(text, "Not named yet. And more.\n")
        // And quitting without a sheet asks nothing and loses nothing.
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 15))
        launch("refused quit", fresh: false)
        XCTAssertEqual(text, "Not named yet. And more.\n")
    }

    /// The app saves by itself a while after the last letter. Closing waits for that, and must not wait forever.
    func testABookThatSavedItselfCloses() {
        for (round, pause) in [0.0, 2, 30].enumerated() {
            launch("saved itself \(round)", fresh: true, ["RehearsalSample": "cast"])
            page.click()
            app.typeKey(.downArrow, modifierFlags: .command)
            app.typeText(" Kept by itself.")
            Thread.sleep(forTimeInterval: pause)
            app.typeKey("w", modifierFlags: .command)
            assertGoes(app.windows["The Salt Ferry"], "The book, \(pause) seconds after writing")
            app.typeKey("q", modifierFlags: .command)
            XCTAssertTrue(app.wait(for: .notRunning, timeout: 15), "It didn't quit, \(pause) seconds after writing")
        }
    }

    /// The second click comes while the book is being saved because of the first.
    func testClosingTwiceAtOnceCloses() {
        launch("closed twice", fresh: true, ["RehearsalSample": "cast"])
        page.click()
        app.typeText("Once more. ")
        app.windows.firstMatch.buttons[XCUIIdentifierCloseWindow].doubleClick()
        assertGoes(app.windows["The Salt Ferry"], "The book")
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 15))
    }

    func testAProjectWithoutANameThatSavedItselfStillAsks() {
        launch("unnamed saved itself")
        app.typeText("Not named yet.")
        Thread.sleep(forTimeInterval: 30)
        app.typeKey("w", modifierFlags: .command)
        assertComes(app.windows.firstMatch.sheets.firstMatch, "The question whether to keep it")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertEqual(text, "Not named yet.\n")
    }

    func testAProjectTheAuthorDeletesDoesNotComeBack() {
        launch("deleting")
        app.typeText("Not wanted.")
        let window = app.windows.firstMatch, sheet = window.sheets.firstMatch
        app.typeKey("w", modifierFlags: .command)
        assertComes(sheet, "The question whether to keep it")
        sheet.buttons["Delete"].firstMatch.click()
        assertGoes(window, "The window")
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 15))
        launch("deleting", fresh: false)
        XCTAssertFalse(text.contains("Not wanted."))
    }

    func testKeyboardAlone() {
        launch("keyboard", ["RehearsalSample": "novel"])
        let first = text
        app.typeKey(.downArrow, modifierFlags: [.command, .option])
        XCTAssertNotEqual(text, first)
        app.typeKey(.upArrow, modifierFlags: [.command, .option])
        XCTAssertEqual(text, first)
        app.typeKey("+", modifierFlags: .command)
        app.typeKey("0", modifierFlags: .command)
        app.typeKey("s", modifierFlags: [.command, .control])
        app.typeKey("s", modifierFlags: [.command, .control])
        app.typeText("Typed. ")
        XCTAssertTrue(text.contains("Typed. "))
        // Into the sidebar, down to another row, and back to the text there.
        app.typeKey(.leftArrow, modifierFlags: [.command, .option])
        keep("sidebar-with-the-keyboard")
        assertReadable("The crossing", "with the keyboard")
        for _ in 1...4 { app.typeKey(.downArrow, modifierFlags: []) }
        XCTAssertFalse(text.contains("Typed. "))
        app.typeKey(.return, modifierFlags: [])
        app.typeText("Elsewhere. ")
        XCTAssertTrue(text.contains("Elsewhere. "))
    }

    func testAccessibility() throws {
        launch("audit", ["RehearsalSample": "novel"])
        // Contrast is judged on the pictures; the audit counts text under the glass of the toolbar as well.
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .parentChild, .action]) { issue in
            print("AUDIT \(issue.auditType) \(issue.compactDescription) \(issue.element?.debugDescription.prefix(200) ?? "")")
            // The parts of windows and menus that AppKit makes are not ours to describe.
            guard let element = issue.element else { return true }
            return [.window, .menuBar, .menuBarItem, .toolbar, .scrollBar, .splitter, .group, .splitGroup].contains(element.elementType)
        }
    }

    // MARK: Pictures

    func testPictures() {
        launch("novel", ["RehearsalSample": "novel", "RehearsalLook": "light"])
        keep("light")
        app.outlines.staticTexts["Low water"].firstMatch.click()
        keep("part-page")
        app.terminate()
        launch("dark", ["RehearsalSample": "novel", "RehearsalLook": "dark"])
        keep("dark")
        app.terminate()
        launch("narrow", ["RehearsalSample": "novel", "RehearsalLook": "light", "RehearsalSize": "420x640"])
        keep("narrow")
        app.terminate()
        launch("wide", ["RehearsalSample": "novel", "RehearsalLook": "light", "RehearsalSize": "1800x950"])
        keep("wide")
    }

    func testPicturesOfUnusualStates() {
        launch("title", ["RehearsalSample": "long title", "RehearsalLook": "light"])
        keep("long-title")
        app.terminate()
        launch("none", ["RehearsalSample": "no chapters", "RehearsalLook": "light"])
        keep("no-chapters")
        app.terminate()
        launch("large", ["RehearsalSample": "novel", "RehearsalLook": "dark", "TextSize": "31"])
        keep("large-text-dark")
        app.terminate()
        launch("long", ["RehearsalSample": "long", "RehearsalLook": "light"])
        keep("long-project")
    }

    /// Only the system can turn this on, so the checks do that first and run this test by itself.
    func testPicturesWithMoreContrast() throws {
        try XCTSkipUnless(NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast, "Increase contrast is off")
        launch("contrast", ["RehearsalSample": "novel", "RehearsalLook": "light"])
        keep("contrast")
        app.terminate()
        launch("dark contrast", ["RehearsalSample": "novel", "RehearsalLook": "dark"])
        keep("contrast-dark")
        app.terminate()
        launch("styles contrast", ["RehearsalSample": "styles", "RehearsalLook": "light", "RehearsalSize": "1000x1000"])
        keep("contrast-styles")
        app.terminate()
        launch("labels contrast", ["RehearsalSample": "labels", "RehearsalLook": "light"])
        keep("contrast-labels")
    }

    // MARK: Sections and styles

    private func row(_ title: String) -> XCUIElement { sidebar.staticTexts[title].firstMatch }

    private func assertReadable(_ title: String, _ when: String, line: UInt = #line) {
        assertReadable(row(title), "\(title), \(when),", line: line)
    }

    func testSectionMenuPutsThingsWhereTheyBelong() {
        launch("sections", ["RehearsalSample": "novel", "RehearsalLook": "light"])
        let plus = addButton
        XCTAssertTrue(plus.waitForExistence(timeout: 5), app.windows.firstMatch.toolbars.firstMatch.debugDescription)
        plus.click()
        Thread.sleep(forTimeInterval: 0.6)
        keepScreen("add-button-open")
        // Only what is on screen: the menu bar has items of the same name, without a size while it is closed.
        func isBehindPlus(_ title: String) -> Bool {
            app.menuItems.matching(NSPredicate(format: "title == %@", title)).allElementsBoundByIndex
                .contains { $0.frame.width > 0 && $0.frame.minY > plus.frame.minY }
        }
        for title in ["New chapter", "Add notes"] { XCTAssertTrue(isBehindPlus(title), "\(title) is behind the + button") }
        // A scene has a button of its own, and the book has a dedication already. The Section menu has both.
        for title in ["New scene", "Go to dedication", "Add dedication"] { XCTAssertFalse(isBehindPlus(title), "\(title) is behind the + button") }
        app.typeKey(.escape, modifierFlags: [])
        app.menuBars.menuBarItems["Section"].click()
        Thread.sleep(forTimeInterval: 0.6)
        keepScreen("section-menu-open")
        // Rows are dragged. A menu for every step would be tiring.
        let moves = app.menuBars.menuBarItems["Section"].menuItems.matching(NSPredicate(format: "title BEGINSWITH 'Move '"))
        XCTAssertEqual(moves.count, 0)
        app.menuBars.menuItems["Add title page"].click()
        app.typeText("The Salt Ferry")
        XCTAssertEqual(text, "The Salt Ferry\n")
        XCTAssertLessThan(row("Title page").frame.minY, row("Dedication").frame.minY)
        // There is one dedication, so the item leads there.
        choose("Section", "Go to dedication")
        wait("The dedication is on the page") { self.text == "For whoever kept the lamp lit.\n" }
        app.typeText("Yes: ")
        XCTAssertTrue(text.hasPrefix("Yes: "))
        // A part begins at the current chapter, and its name is what is typed.
        row("A letter under the chair").click()
        Thread.sleep(forTimeInterval: 0.4)
        choose("Section", "New part")
        app.typeText("Slack water\r")
        // The names in the sidebar wait until the hands rest.
        wait("The new part has its name") { self.row("Slack water").exists }
        XCTAssertLessThan(row("Slack water").frame.minY, row("A letter under the chair").frame.minY)
        XCTAssertGreaterThan(row("Slack water").frame.minY, row("The crossing").frame.minY)
    }

    func testAsterisksMakeASceneAndStylesFollowTheirRules() {
        launch("asterisks")
        app.typeText("First.\r***\rSecond.")
        XCTAssertEqual(text, "First.\nSecond.\n")
        wait("Two scenes are listed") { self.row("First.").exists && self.row("Second.").exists }
        // The first scenes of a book stand inside their chapter.
        XCTAssertGreaterThan(row("First.").frame.minX, row("Chapter 1").frame.minX + 8)
        app.typeKey("1", modifierFlags: [.command, .option])
        app.menuBars.menuBarItems["Format"].click()
        XCTAssertTrue(app.menuBars.menuItems["Heading"].isEnabled)
        Thread.sleep(forTimeInterval: 0.6)
        keepScreen("format-menu-open")
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey(.escape, modifierFlags: [])
        app.typeText("\rAfter.")
        XCTAssertEqual(text, "First.\nSecond.\nAfter.\n")
    }

    // MARK: Buttons for writing

    private func button(_ label: String) -> XCUIElement {
        app.windows.firstMatch.toolbars.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }
    private var addButton: XCUIElement {
        app.windows.firstMatch.toolbars.descendants(matching: .any)
            .matching(NSPredicate(format: "label IN %@ OR title == 'Add'", ["Add", "Add a section"])).firstMatch
    }
    private var styles: XCUIElement { app.popovers.firstMatch }
    private func style(_ title: String) -> XCUIElement { styles.radioButtons[title].firstMatch }
    private func isMarked(_ element: XCUIElement) -> Bool { (element.value as? NSNumber)?.intValue == 1 || element.value as? String == "1" }

    private func openStyles() {
        button("Text styles").click()
        wait("The styles are open") { self.styles.exists && self.styles.radioButtons.count > 0 }
    }

    /// The one place in these tests that knows the shortcut.
    private func callStyles() { app.typeKey("/", modifierFlags: .command) }
    private var newSceneRow: XCUIElement { styles.buttons["New scene"].firstMatch }

    func testStylesBehindTheButton() {
        launch("buttons", ["RehearsalSample": "novel", "RehearsalLook": "light"])
        let before = text
        app.typeKey(.upArrow, modifierFlags: .command)
        app.typeKey(.rightArrow, modifierFlags: [.shift, .option])
        openStyles()
        // The same styles as in the Format menu, in the same order.
        let shown = styles.radioButtons.allElementsBoundByIndex.map(\.label)
        let offered = app.menuBars.menuBarItems["Format"].menuItems.allElementsBoundByIndex.map(\.title)
        XCTAssertEqual(offered.filter(shown.contains), shown)
        XCTAssertEqual(shown.first, "Body text")
        XCTAssertFalse(newSceneRow.exists, "It has a button of its own beside this one")
        XCTAssertTrue(isMarked(style("Body text")), style("Body text").debugDescription)
        style("Quote").click()
        wait("Choosing closes them") { !self.styles.exists }
        // The word is still selected and the page has the keyboard, so typing replaces it.
        app.typeText("Typed")
        XCTAssertEqual(text, "Typed" + before.drop { !$0.isWhitespace })
        openStyles()
        XCTAssertTrue(isMarked(style("Quote")), style("Quote").debugDescription)
        XCTAssertFalse(isMarked(style("Body text")))
        app.typeKey(.escape, modifierFlags: [])
        wait("Escape closes them") { !self.styles.exists }
    }

    func testStylesWithTheKeyboard() {
        launch("button keys")
        app.typeText("One.")
        callStyles()
        wait("The styles are open") { self.style("Body text").exists }
        // From body text one down to the heading.
        app.typeKey(.downArrow, modifierFlags: [])
        app.typeKey(.return, modifierFlags: [])
        wait("Choosing closes them") { !self.styles.exists }
        app.typeText(" Two.")
        XCTAssertEqual(text, "One. Two.\n")
        callStyles()
        wait("The heading is marked") { self.isMarked(self.style("Heading")) }
        // Bold stays open, because italic may be wanted as well.
        app.typeKey("b", modifierFlags: .command)
        wait("Bold is marked") { self.isMarked(self.styles.descendants(matching: .any).matching(NSPredicate(format: "label == 'Bold'")).firstMatch) }
        keepScreen("text-styles-bold")
        callStyles()
        wait("The shortcut closes them") { !self.styles.exists }
        app.typeText(" Three.")
        XCTAssertEqual(text, "One. Two. Three.\n")
    }

    func testStylesAtTheCursor() {
        launch("cursor", ["RehearsalSample": "novel", "RehearsalLook": "light"])
        let before = text
        app.typeKey(.upArrow, modifierFlags: .command)
        callStyles()
        wait("They open at the cursor") { self.newSceneRow.exists }
        XCTAssertLessThan(styles.frame.minY, page.frame.midY)
        // Up from the first style leads to bold, and escape leaves everything as it was.
        app.typeKey(.upArrow, modifierFlags: [])
        app.typeKey(.escape, modifierFlags: [])
        wait("Escape closes them") { !self.styles.exists }
        XCTAssertEqual(text, before)
        app.typeText("Here. ")
        XCTAssertEqual(text, "Here. " + before)
        // To the last row with the keyboard.
        callStyles()
        wait("They open at the cursor") { self.newSceneRow.exists }
        for _ in 0..<12 { app.typeKey(.downArrow, modifierFlags: []) }
        app.typeKey(.return, modifierFlags: [])
        wait("Choosing closes them") { !self.styles.exists }
        app.typeText("There. ")
        XCTAssertEqual(text, "Here. \nThere. " + before)
    }

    func testStylesFromARightClick() {
        launch("right click", ["RehearsalSample": "novel", "RehearsalLook": "light"])
        page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).rightClick()
        Thread.sleep(forTimeInterval: 0.6)
        keepScreen("right-click-menu")
        choose(inOpenMenu: "Show text styles")
        wait("The styles are open") { self.newSceneRow.exists }
    }

    func testPicturesOfStylesAtTheCursor() {
        for look in ["light", "dark"] {
            launch("cursor \(look)", ["RehearsalSample": "novel", "RehearsalLook": look])
            for _ in 0..<4 { app.typeKey(.downArrow, modifierFlags: []) }
            callStyles()
            wait("They are open") { self.newSceneRow.exists }
            Thread.sleep(forTimeInterval: 0.6)
            keepScreen("text-styles-at-the-cursor-\(look)")
            app.terminate()
        }
        // Words at the lower right, where there is no room below them in the window.
        launch("cursor edge", ["RehearsalSample": "novel", "RehearsalLook": "light", "RehearsalSize": "700x420"])
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.9)).doubleClick()
        callStyles()
        wait("They are open") { self.newSceneRow.exists }
        Thread.sleep(forTimeInterval: 0.6)
        keepScreen("text-styles-beside-a-selection-at-the-edge")
        XCTAssertTrue(XCUIScreen.main.screenshot().image.size.height > styles.frame.maxY)
    }

    // MARK: Footnotes and pictures

    private func openTheChart(_ folder: String, _ look: String) {
        launch(folder, ["RehearsalSample": "notes and pictures", "RehearsalLook": look, "RehearsalSize": "1080x1000"])
        row("The chart").click()
        wait("The chapter is open") { self.text.hasPrefix("The chart had been drawn") }
    }

    private func footnote(_ number: Int) -> XCUIElement {
        app.windows.firstMatch.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Footnote \(number)")).firstMatch
    }

    func testAFootnoteOpensAndTakesWords() {
        openTheChart("footnote", "light")
        let before = text
        XCTAssertTrue(footnote(2).exists)
        footnote(2).click()
        let note = app.popovers.textViews.firstMatch
        wait("The note is open") { note.exists }
        app.typeText(" Yet.")
        XCTAssertEqual(note.value as? String, "By whom, nobody has ever said. Yet.\n")
        app.typeKey("z", modifierFlags: .command)
        XCTAssertEqual(note.value as? String, "By whom, nobody has ever said.\n")
        app.typeKey(.escape, modifierFlags: [])
        wait("The note is closed") { !note.exists }
        XCTAssertEqual(text, before)
        // The caret is right behind the number, so a letter doesn't replace it.
        app.typeText("x")
        XCTAssertTrue(footnote(2).exists, "A letter replaced the footnote")
        XCTAssertEqual(text.count, before.count + 1)
        app.typeKey("z", modifierFlags: .command)
        XCTAssertEqual(text, before)
        footnote(2).click()
        wait("The note is open again") { note.exists }
        // A click anywhere else closes it too.
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.95)).click()
        wait("A click closes the note") { !note.exists }
        XCTAssertEqual(text, before)
    }

    /// The number is the button of its note.
    func testPressingANumberTwiceInQuickSuccession() {
        openTheChart("footnote twice", "light")
        let before = text, note = app.popovers.textViews.firstMatch
        footnote(2).click()
        assertComes(note, "The note")
        footnote(2).click()
        assertGoes(note, "The note")
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertFalse(note.exists, "The click that closed it opened it again")
        footnote(2).click()
        assertComes(note, "The note")
        app.typeKey(.escape, modifierFlags: [])
        footnote(2).click()
        assertComes(note, "The note, right after Escape")
        app.typeText(" Yet.")
        wait("The keyboard is in the note") { note.value as? String == "By whom, nobody has ever said. Yet.\n" }
        app.typeKey(.escape, modifierFlags: [])
        assertGoes(note, "The note")
        XCTAssertEqual(text, before)
    }

    func testPicturesOfFootnotesAndPictures() {
        for look in ["light", "dark"] {
            openTheChart("elements \(look)", look)
            wait("The picture has its description") {
                self.app.windows.firstMatch.images.matching(NSPredicate(format: "label CONTAINS %@", "A small boat")).firstMatch.exists
            }
            Thread.sleep(forTimeInterval: 1)
            keepScreen("notes-and-pictures-\(look)")
            assertReadable("The chart", "after a click, \(look)")
            footnote(2).click()
            wait("The note is open") { self.app.popovers.textViews.firstMatch.exists }
            Thread.sleep(forTimeInterval: 0.6)
            keepScreen("footnote-open-\(look)")
            assertReadable("The chart", "while a footnote is open, \(look)")
            assertReadable("The ledger", "beside the chosen row, \(look)")
            app.terminate()
        }
    }

    /// Below the last row there is nothing to choose. An empty menu would show as a small white dot.
    func testARightClickBelowTheRowsOpensNothing() {
        launch("no menu", ["RehearsalSample": "cast"])
        let window = app.windows.firstMatch, sidebar = window.outlines.firstMatch
        XCTAssertTrue(sidebar.waitForExistence(timeout: 5))
        sidebar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).rightClick()
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(window.menus.count, 0)
        sidebar.staticTexts["The lamp"].firstMatch.rightClick()
        wait("A row has a menu") { window.menus.count > 0 }
        app.typeKey(.escape, modifierFlags: [])
    }

    // MARK: Labels and word counts

    private func isLabelled(_ title: String, _ label: String) -> Bool { row(title).exists && row(title).label.hasSuffix(", label \(label)") }
    private var wordCount: XCUIElement { app.windows.firstMatch.buttons["WordCount"].firstMatch }
    private var labelFilter: XCUIElement { app.windows.firstMatch.buttons["LabelFilter"].firstMatch }
    private var endFilter: XCUIElement { app.windows.firstMatch.buttons["EndFilter"].firstMatch }

    func testLabelsFromTheMenus() {
        launch("labels", ["RehearsalSample": "novel", "RehearsalLook": "light"])
        // Nobody has used a label in this book, so they are behind one item and nowhere else.
        XCTAssertTrue(wordCount.waitForExistence(timeout: 5))
        XCTAssertFalse(labelFilter.exists)
        row("A letter under the chair").rightClick()
        Thread.sleep(forTimeInterval: 0.5)
        keepScreen("labels-in-the-menu-of-a-row")
        choose(inOpenMenu: "Label")
        choose(inOpenMenu: "Needs work")
        wait("The row has it") { self.isLabelled("A letter under the chair", "Needs work") }
        wait("The rows with one label can be shown now") { self.labelFilter.exists }
        // The menu bar is about the row the author is at.
        row("Three bells for the door").click()
        Thread.sleep(forTimeInterval: 0.4)
        choose("Section", "Done")
        wait("This one too") { self.isLabelled("Three bells for the door", "Done") }
        app.typeKey("z", modifierFlags: .command)
        wait("Undone") { self.row("Three bells for the door").label.hasSuffix("Three bells for the door") }
        XCTAssertTrue(isLabelled("A letter under the chair", "Needs work"))
    }

    func testShowingOnlyOneLabel() {
        launch("filter", ["RehearsalSample": "labels", "RehearsalLook": "light"])
        XCTAssertTrue(row("High water").exists)
        XCTAssertFalse(endFilter.exists)
        labelFilter.click()
        choose(inOpenMenu: "Only “Needs work”")
        wait("The others are gone") { !self.row("High water").exists && !self.row("A letter under the chair").exists }
        XCTAssertTrue(row("The lamp house, before").exists && row("Cut: the auction").exists)
        // Nothing can be moved to a place that can't be seen.
        let before = row("Cut: the auction").frame.minY
        drag("Cut: the auction", below: "Low water", holding: 0.5)
        app.typeKey(.upArrow, modifierFlags: [.command, .control])
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertEqual(row("Cut: the auction").frame.minY, before, accuracy: 1)
        keep("only-one-label")
        endFilter.click()
        wait("Everything is back") { self.row("High water").exists && self.row("Dedication").exists && !self.endFilter.exists }
    }

    func testTheWordCountFollowsAndTakesATarget() {
        launch("counting")
        app.typeText("One two three.")
        wait("The words are counted") { self.wordCount.label == "3 words in this chapter" }
        let line = wordCount.frame
        wordCount.click()
        let target = app.popovers.buttons["Target for this chapter"].firstMatch
        let box = app.popovers.textFields["Target for this chapter"].firstMatch
        let note = app.popovers.staticTexts["Today’s target counts only the words you write."].firstMatch
        wait("The counts are open") { target.exists }
        XCTAssertFalse(app.popovers.textFields.firstMatch.exists, "A box is there before anybody asked for one")
        XCTAssertFalse(note.exists, "It explains a target nobody has set")
        XCTAssertTrue(app.popovers.buttons["Today, 3 written"].exists)
        target.click()
        assertComes(box, "The box for the target")
        app.typeText("2000\r")
        assertGoes(box, "The box for the target")
        wait("The target is there") { self.wordCount.label == "3 of 2,000 words in this chapter" }
        // The words are shorter now, by themselves. The button is not, or it would slip out from under the pointer.
        XCTAssertEqual(wordCount.frame, line)
        Thread.sleep(forTimeInterval: 0.4)
        keepScreen("word-count-open")
        app.popovers.buttons["Target for today"].firstMatch.click()
        app.typeText("500\r")
        assertComes(note, "What today’s target counts")
        target.click()
        assertComes(box, "The box for the target, again")
        app.typeKey("a", modifierFlags: .command)
        app.typeKey(.delete, modifierFlags: [])
        app.typeKey(.return, modifierFlags: [])
        wait("It is gone") { self.wordCount.label == "3 words in this chapter" }
        app.typeKey(.escape, modifierFlags: [])
        wait("The counts are closed") { !target.exists }
        app.typeText(" Four.")
        wait("It goes on counting") { self.wordCount.label == "4 words in this chapter" }
        XCTAssertEqual(text, "One two three. Four.\n")
        // The whole line opens it, also where there are no words.
        wordCount.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).click()
        assertComes(target, "The counts, from the end of the line")
    }

    func testEditingLabels() {
        launch("label editor", ["RehearsalSample": "labels", "RehearsalLook": "light"])
        choose("Section", "Edit labels…")
        let sheet = app.windows.firstMatch.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        sheet.buttons["New label"].firstMatch.click()
        Thread.sleep(forTimeInterval: 0.5)
        app.typeKey("a", modifierFlags: .command)
        app.typeText("Too long")
        sheet.buttons["Rose"].firstMatch.click()
        Thread.sleep(forTimeInterval: 0.4)
        keepScreen("editing-labels")
        sheet.buttons["Done"].firstMatch.click()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        choose("Too long", fromMenuOf: row("A letter under the chair"))
        wait("The new label is there") { self.isLabelled("A letter under the chair", "Too long") }
    }

    func testPicturesOfLabels() {
        for look in ["light", "dark"] {
            launch("labels \(look)", ["RehearsalSample": "labels", "RehearsalLook": look])
            wait("The words are counted") { self.wordCount.label.hasSuffix("in this chapter") }
            keep("labels-\(look)")
            wordCount.click()
            wait("The counts are open") { self.app.popovers.buttons["Target for this chapter"].firstMatch.exists }
            Thread.sleep(forTimeInterval: 0.6)
            keepScreen("word-count-\(look)")
            app.typeKey(.escape, modifierFlags: [])
            labelFilter.click()
            Thread.sleep(forTimeInterval: 0.4)
            keepScreen("label-filter-\(look)")
            app.typeKey(.escape, modifierFlags: [])
            choose("Section", "Edit labels…")
            Thread.sleep(forTimeInterval: 0.8)
            keepScreen("label-editor-\(look)")
            app.terminate()
        }
    }

    /// macOS adds items of its own to the menus. One that the app has too would be there twice.
    func testNoMenuSaysAnythingTwice() {
        launch("menus")
        for name in ["File", "Edit", "Format", "Section", "View", "Window"] {
            let title = app.menuBars.menuBarItems[name]
            title.click()
            let items = title.menus.firstMatch.children(matching: .menuItem).allElementsBoundByIndex.map { $0.title.lowercased() }.filter { !$0.isEmpty }
            XCTAssertGreaterThan(items.count, 2, name)
            XCTAssertEqual(Dictionary(grouping: items) { $0 }.filter { $1.count > 1 }.keys.sorted(), [], name)
            if name == "File" { XCTAssertTrue(title.menus.firstMatch.menuItems["Open recent"].exists, "\(items)") }
            app.typeKey(.escape, modifierFlags: [])
        }
    }

    func testNewSceneButton() {
        launch("scene button")
        app.typeText("First.\rSecond.")
        button("New scene").click()
        app.typeText("Third.")
        XCTAssertEqual(text, "First.\nSecond.\nThird.\n")
        wait("Two scenes are listed") { self.row("First.").exists && self.row("Third.").exists }
        app.typeKey("z", modifierFlags: .command)
        app.typeKey("z", modifierFlags: .command)
        XCTAssertEqual(text, "First.\nSecond.\n")
    }

    func testPicturesOfTheStylesButton() {
        for look in ["light", "dark"] {
            launch("open styles \(look)", ["RehearsalSample": "novel", "RehearsalLook": look])
            openStyles()
            Thread.sleep(forTimeInterval: 0.6)
            keepScreen("text-styles-open-\(look)")
            app.terminate()
        }
        launch("open styles play", ["RehearsalSample": "play", "RehearsalLook": "light"])
        openStyles()
        XCTAssertTrue(style("Line").exists)
        XCTAssertFalse(style("Quote").exists)
        Thread.sleep(forTimeInterval: 0.6)
        keepScreen("text-styles-open-play")
    }

    /// The title gives way. The buttons stay, whole and inside the window.
    func testButtonsStayInANarrowWindow() {
        let long = "The long and winding account of the ferry that crossed the salt water twice a day"
        for (name, picture) in [("The Salt Ferry", "narrow-short-book-title"), (long, "narrow-long-book-title")] {
            launch("narrow buttons", ["RehearsalSample": "novel", "RehearsalLook": "light", "RehearsalSize": "380x640", "RehearsalName": name])
            let window = app.windows.firstMatch.frame
            var last = window.minX
            for (label, button) in [("Text styles", button("Text styles")), ("New scene", button("New scene")), ("Add", addButton), ("Inspector", button("Inspector"))] {
                XCTAssertTrue(button.exists, "\(label) is not in the toolbar beside \(name)")
                guard button.exists else { continue }
                let frame = button.frame
                XCTAssertTrue(frame.width > 20 && window.contains(frame) && frame.minX >= last, "\(label) \(frame) in \(window)")
                last = frame.maxX
            }
            keep(picture)
            if name == long {
                openStyles()
                Thread.sleep(forTimeInterval: 0.6)
                keepScreen("text-styles-open-narrow")
                app.typeKey(.escape, modifierFlags: [])
            }
            // With room again the title is back. See Rehearsal for these keys.
            app.typeKey("9", modifierFlags: [.control, .option, .command])
            wait("The title is back") { self.app.windows.firstMatch.staticTexts.allElementsBoundByIndex.contains { $0.value as? String == name } }
            app.terminate()
        }
    }

    func testNamingAndDeletingInTheSidebar() {
        launch("naming", ["RehearsalSample": "novel", "RehearsalLook": "light"])
        row("A letter under the chair").doubleClick()
        let field = sidebar.textFields.firstMatch
        wait("The row can be typed in") { field.exists }
        app.typeText("The short")
        keep("naming-a-row")
        app.typeText(" leg\r")
        XCTAssertTrue(row("The short leg").waitForExistence(timeout: 5))
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(row("A letter under the chair").waitForExistence(timeout: 5))
        // Escape keeps the old name.
        app.typeKey("r", modifierFlags: [.command, .option])
        app.typeText("Never")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(row("A letter under the chair").waitForExistence(timeout: 5))
        XCTAssertFalse(row("Never").exists)
        // With the keyboard: into the list, and delete.
        app.typeKey(.leftArrow, modifierFlags: [.command, .option])
        app.typeKey(.delete, modifierFlags: [])
        XCTAssertTrue(row("A letter under the chair").waitForNonExistence(timeout: 5))
        app.menuBars.menuBarItems["Edit"].click()
        XCTAssertTrue(app.menuBars.menuItems["Undo delete “A letter under the chair”"].exists)
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(row("A letter under the chair").waitForExistence(timeout: 5))
        XCTAssertEqual(text, "It took him until dark to work the letter free.\n")
    }

    func testMovingInTheSidebar() {
        launch("moving", ["RehearsalSample": "novel", "RehearsalLook": "light"])
        func isAbove(_ first: String, _ second: String) -> Bool { row(first).frame.minY < row(second).frame.minY }
        row("A letter under the chair").click()
        app.typeKey(.upArrow, modifierFlags: [.command, .control])
        wait("One step up") { isAbove("A letter under the chair", "The crossing") }
        app.typeKey("z", modifierFlags: .command)
        wait("Undone") { isAbove("The crossing", "A letter under the chair") }

        // Dragged below the last chapter of the other part.
        drag("A letter under the chair", below: "Three bells for the door", holding: 0.5)
        wait("It is in the other part") { isAbove("Three bells for the door", "A letter under the chair") }
        app.typeKey("z", modifierFlags: .command)
        wait("One undo") { isAbove("A letter under the chair", "Three bells for the door") }
    }

    /// Whatever is done to several rows, it is done to all of them, and what is for one row can't be chosen.
    func testSeveralRowsAtOnce() {
        launch("several rows", ["RehearsalSample": "novel", "RehearsalLook": "light"])
        // The third has no title, so it is called by its number, and that changes as soon as it is the first.
        let first = "The crossing", second = "A letter under the chair", third = "Chapter 3", thirdOnTop = "Chapter 1"
        func isAbove(_ first: String, _ second: String) -> Bool {
            row(first).exists && row(second).exists && row(first).frame.minY < row(second).frame.minY
        }
        func selectBoth() {
            row(first).click()
            XCUIElement.perform(withKeyModifiers: .command) { row(second).click() }
        }
        selectBoth()
        app.typeKey(.downArrow, modifierFlags: [.command, .control])
        wait("Both are below the third, in their order") { isAbove(thirdOnTop, first) && isAbove(first, second) }
        app.typeKey(.upArrow, modifierFlags: [.command, .control])
        wait("They are still selected, and go back together") { isAbove(first, second) && isAbove(second, third) }

        app.menuBars.menuBarItems["Section"].click()
        wait("The menu says what it is about") { self.app.menuBars.menuItems["Delete 2 chapters"].firstMatch.isEnabled }
        XCTAssertFalse(app.menuBars.menuItems["Rename"].firstMatch.isEnabled)
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey(.delete, modifierFlags: [])
        wait("Both are gone") { !self.row(first).exists && !self.row(second).exists }
        app.typeKey("z", modifierFlags: .command)
        wait("One undo brings both back") { self.row(first).exists && self.row(second).exists }

        // By the mouse, from one of them to the end of the other part.
        selectBoth()
        drag(second, below: "Three bells for the door", holding: 0.5)
        wait("Both are in the other part, in their order") { isAbove("Three bells for the door", first) && isAbove(first, second) }
        app.typeKey("z", modifierFlags: .command)
        wait("One undo for both") { isAbove(second, third) }
    }

    func testStepsWithTheKeyboard() {
        launch("steps", ["RehearsalSample": "novel", "RehearsalLook": "light"])
        func order(_ titles: String...) -> Bool {
            let places = titles.map { row($0).frame.minY }
            return zip(places, places.dropFirst()).allSatisfy { $0 < $1 }
        }
        let letter = "A letter under the chair", bells = "Three bells for the door"
        // From the list, where the keyboard stays.
        row(letter).click()
        wait("Its text is on the page") { self.text.hasPrefix("It took him") }
        app.typeKey(.leftArrow, modifierFlags: [.command, .option])
        // Below Chapter 3, between the parts, into the next part, and below its first chapter.
        for _ in 0..<4 { app.typeKey(.downArrow, modifierFlags: [.command, .control]) }
        wait("Four steps down lead below the first chapter of the next part") { order("High water", bells, letter) }
        app.typeKey(.upArrow, modifierFlags: [])
        wait("The arrows still belong to the list") { self.text.hasPrefix("There was no wind") }
        app.typeKey("z", modifierFlags: .command)
        wait("One undo for all four") { order("The crossing", letter, "High water", bells) }

        // While writing, the caret stays in the same words.
        row(letter).click()
        wait("Its text is on the page") { self.text.hasPrefix("It took him") }
        app.typeKey(.upArrow, modifierFlags: .command)
        app.typeText("Again: ")
        app.typeKey(.upArrow, modifierFlags: [.command, .control])
        wait("One step up") { order("Low water", letter, "The crossing") }
        app.typeText("it ")
        XCTAssertEqual(text, "Again: it It took him until dark to work the letter free.\n")
        // With Shift the same arrows select text, as everywhere on the Mac.
        app.typeKey(.upArrow, modifierFlags: [.command, .shift])
        app.typeText("Once ")
        XCTAssertEqual(text, "Once It took him until dark to work the letter free.\n")
        XCTAssertTrue(order("Low water", letter, "The crossing"))
    }

    /// In a list longer than the window, the marked row stays in sight.
    func testStepsScrollALongList() {
        launch("long steps", ["RehearsalSample": "many chapters", "RehearsalLook": "light"])
        row("Day 1").click()
        let words = text
        for _ in 0..<30 { app.typeKey(.downArrow, modifierFlags: [.command, .control]) }
        wait("The row is still in the window") { self.app.windows.firstMatch.frame.contains(self.row("Day 1").frame) }
        XCTAssertGreaterThan(row("Day 1").frame.minY, row("Day 31").frame.minY)
        XCTAssertEqual(text, words)
        app.typeKey("z", modifierFlags: .command)
        wait("One undo") { self.row("Day 1").frame.minY < self.row("Day 2").frame.minY }
    }

    private func point(_ title: String, _ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        row(title).coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    private func drag(_ title: String, below other: String, holding: TimeInterval) {
        drag(title, to: point(other, 0.4, 0.95), holding: holding)
    }

    /// - Parameter picture: taken while the row is still held.
    private func drag(_ title: String, to target: XCUICoordinate, holding: TimeInterval, picture: String? = nil) {
        if let picture {
            // The way there takes longer the further it is, and the drag ends on its own. The middle of the hold is
            // safe from both ends.
            let start = point(title, 0.3, 0.5).screenPoint, end = target.screenPoint
            let way = Double(hypot(end.x - start.x, end.y - start.y)) / Self.dragSpeed
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2 + way + holding / 2) {
                MainActor.assumeIsolated { self.keepScreen(picture) }
            }
        }
        drag(point(title, 0.3, 0.5), to: target, holding: holding)
    }

    func testDraggingASceneToAnotherChapter() {
        launch("dragging scene", ["RehearsalSample": "novel", "RehearsalLook": "dark"])
        let scene = "The lamp house, before", letter = "A letter under the chair"
        drag(scene, to: point(letter, 0.4, 0.5), holding: 4, picture: "dragging-a-scene")
        wait("It left its chapter") { !self.row(scene).exists }
        row(letter).click()
        wait("It is the last scene of the other one") {
            self.row(scene).exists && self.row(scene).frame.minY > self.row(letter).frame.minY
                && self.row(scene).frame.minY < self.row("Chapter 3").frame.minY
        }
        wait("Its text went along") { self.text.hasPrefix("It took him") && self.text.contains("On the last page there was a different hand.") }
        app.typeKey("z", modifierFlags: .command)
        wait("One undo") { self.row(scene).exists && self.row(scene).frame.minY < self.row(letter).frame.minY }
    }

    /// At the lower edge of a chapter's row a scene lands behind its last one while the chapter is closed, and before
    /// its first one when it is open. So where it lands says whether the chapter opened.
    func testAClosedChapterOpensUnderADrag() {
        launch("dragging over", ["RehearsalSample": "novel", "RehearsalLook": "light"])
        let scene = "The lamp house, before", hat = "The harbour master slept in his hat."
        XCTAssertFalse(row(hat).exists)
        // A title is half as high as its row.
        drag(scene, to: point("Chapter 3", 0.4, 1.35), holding: 4, picture: "dragging-over-a-closed-chapter")
        row("Chapter 3").click()
        wait("The scene is the first of that chapter") { self.text.hasPrefix("His father had kept the light") && self.text.contains(hat) }
    }

    func testDraggingAChapterToAnEmptyNotPlaced() {
        launch("dragging aside", ["RehearsalSample": "nothing aside", "RehearsalLook": "light"])
        let chapter = "A letter under the chair", aside = row("Not placed")
        XCTAssertFalse(aside.exists)
        // Its heading appears one gap below the last row, as every heading does.
        let step = row("Epigraph").frame.minY - row("Dedication").frame.minY
        let below = point("Acknowledgements", 0.3, 0.5)
        // Let go over the left half of the page, nothing happens, and the heading goes again. The right half opens the chapter.
        drag(chapter, to: page.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)), holding: 0.5)
        wait("The heading is gone") { !aside.exists }
        XCTAssertLessThan(row("The crossing").frame.minY, row(chapter).frame.minY)
        XCTAssertLessThan(row(chapter).frame.minY, row("Chapter 3").frame.minY)

        drag(chapter, to: below.withOffset(CGVector(dx: 0, dy: step * 1.2)), holding: 4, picture: "dragging-a-chapter-aside")
        wait("It is below Not placed") { aside.exists && self.row(chapter).frame.minY > aside.frame.minY }
        app.typeKey("z", modifierFlags: .command)
        wait("One undo") { !aside.exists && self.row(chapter).frame.minY < self.row("Chapter 3").frame.minY }
    }

    func testALongListScrollsUnderADrag() {
        launch("dragging far", ["RehearsalSample": "many chapters", "RehearsalLook": "light"])
        let window = app.windows.firstMatch.frame
        func isSeen(_ day: Int) -> Bool { row("Day \(day)").exists && window.contains(row("Day \(day)").frame) }
        XCTAssertTrue(isSeen(1))
        XCTAssertFalse(isSeen(28))
        let edge = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 1)).withOffset(CGVector(dx: 100, dy: -12))
        drag("Day 1", to: edge, holding: 2, picture: "dragging-far")
        wait("It is below days the window did not reach") {
            isSeen(1) && (28...60).contains { isSeen($0) && self.row("Day \($0)").frame.minY < self.row("Day 1").frame.minY }
        }
        // And back, held over the toolbar, beside its button.
        let top = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 170, dy: 30))
        drag("Day 1", to: top, holding: 3)
        wait("It is the first again") { isSeen(1) && isSeen(2) && self.row("Day 1").frame.minY < self.row("Day 2").frame.minY }
    }

    /// Held still until the end of the list has scrolled past the pointer, and until its beginning has.
    func testARowHeldAtTheEndOfALongListIsNotLost() {
        launch("dragging to the end", ["RehearsalSample": "many chapters", "RehearsalLook": "light"])
        func isAbove(_ one: String, _ other: String) -> Bool {
            row(one).exists && row(other).exists && row(one).frame.minY < row(other).frame.minY
        }
        let window = app.windows.firstMatch
        let bottom = window.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 1)).withOffset(CGVector(dx: 100, dy: -12))
        drag("Day 1", to: bottom, holding: 6)
        wait("It is set aside, below the last day") { isAbove("Day 60", "Day 1") }
        let top = window.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 170, dy: 8))
        drag("Day 1", to: top, holding: 6)
        wait("It is the first again") { isAbove("Day 1", "Day 2") }
    }

    /// Only for the picture, taken while the row is held.
    func testPictureOfDraggingAChapter() {
        launch("dragging", ["RehearsalSample": "novel", "RehearsalLook": "light"])
        drag("A letter under the chair", to: point("Three bells for the door", 0.4, 0.95), holding: 4, picture: "dragging-a-chapter")
    }

    func testPicturesOfQuotes() {
        for look in ["light", "dark"] {
            launch("quotes \(look)", ["RehearsalSample": "quotes", "RehearsalLook": look, "RehearsalSize": "1000x900"])
            keep("quotes-\(look)")
            app.terminate()
        }
        launch("quotes narrow", ["RehearsalSample": "quotes", "RehearsalLook": "light", "RehearsalSize": "420x900", "TextSize": "22"])
        keep("quotes-narrow-large")
    }

    func testPicturesOfTextStyles() {
        for look in ["light", "dark"] {
            launch("styles \(look)", ["RehearsalSample": "styles", "RehearsalLook": look, "RehearsalSize": "1000x1000"])
            keep("styles-\(look)")
            app.terminate()
        }
        launch("styles narrow", ["RehearsalSample": "styles", "RehearsalLook": "light", "RehearsalSize": "420x900", "TextSize": "22"])
        keep("styles-narrow-large")
    }

    private var sidebar: XCUIElement { app.outlines.firstMatch }

    /// The page needs its room first. The sidebar goes and comes back by itself, unless the author decides.
    func testSidebarMakesRoomForThePage() {
        launch("sidebar", ["RehearsalSample": "novel", "RehearsalSize": "900x600"])
        let button = app.windows.firstMatch.toolbars.buttons.firstMatch
        func widen(_ hundreds: Int) { app.typeKey("\(hundreds)", modifierFlags: [.control, .option, .command]) }
        // A row in full inside the window. One that is hidden is gone, or has no place in it.
        let row = sidebar.staticTexts["Dedication"].firstMatch
        func isShown() -> Bool { row.exists && row.frame.width > 20 && app.windows.firstMatch.frame.contains(row.frame) }
        pointElsewhere()
        wait("The sidebar is there at first", isShown)
        let before = sidebar.frame.width

        widen(5)
        wait("It goes when the page gets tight") { !isShown() }
        XCTAssertEqual(app.windows.firstMatch.frame.width, 500, accuracy: 1)
        widen(9)
        wait("It comes back", isShown)
        wait("It has the width it had") { abs(self.sidebar.frame.width - before) < 1.5 }

        widen(5)
        wait("It goes again") { !isShown() }
        button.click()
        wait("The button still shows it", isShown)
        XCTAssertEqual(app.windows.firstMatch.frame.width, 500, accuracy: 1)
        keep("narrow-with-sidebar")
        button.click()
        wait("The button sends it away") { !isShown() }
        widen(9)
        wait("That was no wish for a wide window", isShown)

        button.click()
        wait("The author hides it") { !isShown() }
        widen(5)
        widen(9)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(isShown(), "Room does not bring back what the author hid")
        button.click()
        wait("The author shows it", isShown)
    }

    func testOnlyTheChapterBeingWrittenShowsItsScenes() {
        launch("folding", ["RehearsalSample": "long"])
        func chapter(_ number: Int) -> XCUIElement { sidebar.staticTexts["Chapter \(number)"].firstMatch }
        func isOpen(_ number: Int) -> Bool {
            let next = chapter(number + 1), this = chapter(number)
            return next.frame.minY - this.frame.minY > this.frame.height * 3
        }
        pointElsewhere()
        wait("Chapter 1 shows its scenes") { isOpen(1) }
        XCTAssertFalse(isOpen(2) || isOpen(3) || isOpen(4))

        // The clicked row stays under the pointer, and nothing above it closes yet.
        let place = chapter(3).frame.minY
        chapter(3).click()
        wait("Chapter 3 shows its scenes") { isOpen(3) }
        XCTAssertEqual(chapter(3).frame.minY, place, accuracy: 1)
        XCTAssertTrue(isOpen(1))
        pointElsewhere()
        wait("Chapter 1 closes once the pointer is gone") { !isOpen(1) && isOpen(3) }

        // A chapter opened by hand stays open, and one closed by hand stays closed, also after quitting.
        func turn(_ number: Int) {
            let middle = chapter(number).frame.midY
            let triangle = sidebar.disclosureTriangles.allElementsBoundByIndex.first { abs($0.frame.midY - middle) < 8 }
            XCTAssertNotNil(triangle)
            triangle?.click()
        }
        turn(2)
        wait("Chapter 2 opens") { isOpen(2) }
        turn(3)
        wait("Chapter 3 closes") { !isOpen(3) }
        pointElsewhere()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(isOpen(2) && !isOpen(3))
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
        launch("folding", fresh: false)
        pointElsewhere()
        wait("Both are remembered") { isOpen(2) && !isOpen(3) && !isOpen(1) }
    }

    /// The app has no say in what scroll bars look like. What the person chose for the Mac holds.
    func testScrollBarsFollowTheSystem() {
        var widths: [String: CGFloat] = [:]
        for choice in ["Always", "WhenScrolling"] {
            launch("bars", ["RehearsalSample": "novel", "RehearsalSize": "900x400", "AppleShowScrollBars": choice])
            let list = sidebar.frame, window = app.windows.firstMatch.frame
            widths[choice] = list.width
            // Beside the rows, where the bar is.
            let margin = CGRect(x: list.maxX - window.minX - 9, y: 90, width: 7, height: 100)
            wait("Scroll bars: \(choice)") { self.isBlank(margin) == (choice == "WhenScrolling") }
            keep(choice == "Always" ? "scroll-bars-always" : "scroll-bars-when-scrolling")
            app.terminate()
        }
        // The bar has a margin of its own, so the rows are as wide either way.
        XCTAssertEqual(widths["Always"] ?? 0, widths["WhenScrolling"] ?? 1)
    }

    func testPictureAfterACrash() {
        launch("crash", ["RehearsalSample": "novel", "RehearsalLook": "light"])
        app.typeText("Written just before the lights went out. ")
        Thread.sleep(forTimeInterval: 1.5)
        app.terminate() // Ends the process at once. Nothing is saved on the way out.
        launch("crash", fresh: false, ["RehearsalLook": "light"])
        XCTAssertTrue(text.contains("Written just before the lights went out. "))
        XCTAssertTrue(app.buttons["Go back to last save"].waitForExistence(timeout: 5))
        keep("after-a-crash")
        app.buttons["Go back to last save"].click()
        XCTAssertFalse(text.contains("Written just before the lights went out. "))
        app.typeKey("z", modifierFlags: [.command, .shift])
        XCTAssertTrue(text.contains("Written just before the lights went out. "))
    }
}
