import AppKit
import XCTest

/// Choosing another book, with real files in the app's own folder.
final class LibraryTests: AppTestCase {
    private var library: XCUIElement { app.windows["Library"] }
    private func label(_ text: String) -> XCUIElement { library.staticTexts[text].firstMatch }
    private func label(beginning text: String) -> XCUIElement {
        library.staticTexts.matching(NSPredicate(format: "value BEGINSWITH %@", text)).firstMatch
    }

    /// Goes to a file in the system's panel by its address, with Shift, Command and G.
    private func choose(_ name: String) {
        library.buttons["Find it… The Salt Ferry"].firstMatch.click()
        let panel = library.sheets.firstMatch
        assertComes(panel, "The panel")
        // The panel opens where the file was, but not inside the app's own container, where these are and nobody's books.
        let files = NSPasteboard(name: NSPasteboard.Name("Rehearsal")).string(forType: .string)?.components(separatedBy: "\n") ?? []
        guard let file = files.first(where: { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension == name })
        else { return XCTFail("The app told of \(files.count) files, and not of \(name)") }
        app.typeKey("g", modifierFlags: [.command, .shift])
        Thread.sleep(forTimeInterval: 1)
        app.typeText(file.hasSuffix("/") ? String(file.dropLast()) : file)
        Thread.sleep(forTimeInterval: 1)
        app.typeKey(.return, modifierFlags: [])
        let button = panel.buttons["OKButton"].firstMatch, end = Date().addingTimeInterval(8)
        while !(button.exists && button.isEnabled), Date() < end { Thread.sleep(forTimeInterval: 0.2) }
        XCTAssertTrue(button.exists && button.isEnabled, "\(name) can't be chosen. \(panel.debugDescription)")
        button.click()
    }

    private func openLibrary() {
        app.typeKey("l", modifierFlags: [.command, .shift])
        assertComes(library, "The library")
    }

    func testOpeningAProjectAndComingBackToTheList() {
        launch("library", ["RehearsalLibrary": "real", "RehearsalLook": "light"])
        // The app opens at the page. The library is one step away.
        XCTAssertFalse(library.exists, "The app opens at the page. \(whatIsThere)")
        openLibrary()
        assertComes(label("The Salt Ferry"), "The first project")
        assertComes(label("The Long Tide"), "The second project")
        XCTAssertFalse(label(beginning: "You were in").exists, "Neither was ever opened here")
        keep("library")
        label("The Salt Ferry").click()
        app.typeKey(.return, modifierFlags: [])
        assertComes(app.windows["The Salt Ferry"], "The project's window")
        assertGoes(library, "The library, which has done its work,")
        let ferry = app.windows["The Salt Ferry"], words = ferry.textViews.firstMatch
        let shown = words.value as? String ?? ""
        XCTAssertTrue(shown.contains("flat-bottomed boat"), "The page says: \(shown.prefix(120))")

        // What is written and where the author was both show in the list.
        ferry.outlines.staticTexts["A letter under the chair"].firstMatch.click()
        Thread.sleep(forTimeInterval: 0.5)
        app.typeText("One two three four five. ")
        app.typeKey("s", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 2)
        openLibrary()
        assertComes(label("You were in “A letter under the chair”"), "Where the author was")
        keep("library-with-a-place")

        // Already open, it comes to the front, and there is still one window of it.
        label("The Salt Ferry").doubleClick()
        assertGoes(library, "The library")
        XCTAssertEqual(app.windows.matching(NSPredicate(format: "title == 'The Salt Ferry'")).count, 1, whatIsThere)
        let now = words.value as? String ?? ""
        XCTAssertTrue(now.hasPrefix("One two three four five. "), "The page says: \(now.prefix(120))")
    }

    /// The system's own panel, as a person uses it.
    func testFindingAMissingFileAgain() {
        launch("library lost", ["RehearsalLibrary": "lost", "RehearsalLook": "light"])
        openLibrary()
        assertComes(label(beginning: "It isn’t where it was."), "What became of the file")
        XCTAssertTrue(label("The Salt Ferry").exists, "It keeps its row")
        keep("library-missing")
        // Another project is not taken for it.
        choose("The Long Tide")
        let refusal = library.sheets.staticTexts["That’s another project"].firstMatch
        assertComes(refusal, "The refusal")
        keep("library-another-project")
        library.sheets.buttons["OK"].firstMatch.click()
        XCTAssertTrue(label(beginning: "It isn’t where it was.").exists, "It is still missing. \(whatIsThere)")

        choose("The Salt Ferry again")
        assertGoes(label(beginning: "It isn’t where it was."), "The trouble")
        label("The Salt Ferry").doubleClick()
        assertComes(app.windows["The Salt Ferry again"], "The window of the file that was found")
    }

    /// Unsaved writing never waits unseen: the row of its file says so and opens a copy.
    func testUnsavedWritingWhoseFileIsAwayOpensAsACopy() {
        launch("library unsaved", ["RehearsalLibrary": "unsaved", "RehearsalLook": "light"])
        openLibrary()
        assertComes(label(beginning: "This Mac has unsaved writing for it."), "What waits")
        keep("library-unsaved")
        library.buttons["Open a copy The Salt Ferry"].firstMatch.click()
        assertGoes(library, "The library, which has done its work,")
        let bar = app.staticTexts.matching(NSPredicate(format: "value BEGINSWITH 'This is a copy of your unsaved writing'")).firstMatch
        assertComes(bar, "What this window is")
        let pages = app.textViews.allElementsBoundByIndex.compactMap { $0.value as? String }
        XCTAssertTrue(pages.contains { $0.contains("Only on this Mac. ") }, "The words are on the page. \(whatIsThere)")
        keep("library-unsaved-copy")
        // The writing itself stays for its file.
        openLibrary()
        XCTAssertTrue(label(beginning: "This Mac has unsaved writing for it.").exists, whatIsThere)
    }

    /// Nothing to bring back but a file that is gone: the list says so, instead of an alert.
    func testAFileThatWasOpenAndIsGoneShowsInTheLibrary() {
        launch("library lost open", ["RehearsalLibrary": "lost and open"])
        assertComes(library, "The library")
        assertComes(label(beginning: "It isn’t where it was."), "What became of the file")
        XCTAssertEqual(app.windows.count, 1, whatIsThere)
        XCTAssertFalse(app.dialogs.firstMatch.exists, "An alert came as well. \(whatIsThere)")
    }

    func testTakingOffTheListAndTheTrash() {
        launch("library away", ["RehearsalLibrary": "real", "RehearsalLook": "light"])
        openLibrary()
        let tide = label("The Long Tide")
        assertComes(tide, "The project")
        tide.rightClick()
        Thread.sleep(forTimeInterval: 0.6)
        keepScreen("library-menu")
        app.typeKey(.escape, modifierFlags: [])
        tide.click()
        app.typeKey(.delete, modifierFlags: [])
        assertGoes(tide, "The row that was taken off")
        app.typeKey("z", modifierFlags: .command)
        assertComes(tide, "The row, after Undo,")

        tide.click()
        app.typeKey(.delete, modifierFlags: .command)
        let sheet = library.sheets.firstMatch
        assertComes(sheet, "The question")
        keep("library-trash")
        app.typeKey(.escape, modifierFlags: [])
        assertGoes(sheet, "The question")
        XCTAssertTrue(tide.exists, "Cancel changes nothing. \(whatIsThere)")
        app.typeKey(.delete, modifierFlags: .command)
        assertComes(sheet, "The question")
        sheet.buttons["Move to the Trash"].firstMatch.click()
        assertGoes(tide, "The row of the project in the Trash")
        XCTAssertTrue(label("The Salt Ferry").exists, "The other project stays. \(whatIsThere)")
    }

    func testAccessibilityOfEveryState() throws {
        launch("library audit", ["RehearsalLibrary": "every state"])
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .parentChild, .action]) { issue in
            print("AUDIT \(issue.auditType) \(issue.compactDescription) \(issue.element?.debugDescription.prefix(200) ?? "")")
            guard let element = issue.element else { return true }
            return [.window, .menuBar, .menuBarItem, .toolbar, .scrollBar, .splitter, .group, .table].contains(element.elementType)
        }
    }

    func testPictures() {
        func picture(_ name: String, _ library: String, _ more: [String: String] = [:]) {
            launch("library pictures", ["RehearsalLibrary": library, "RehearsalLook": "light"].merging(more) { $1 })
            Thread.sleep(forTimeInterval: 0.5)
            keep(name)
        }
        for look in ["light", "dark"] {
            picture("library-states-\(look)", "every state", ["RehearsalLook": look, "RehearsalSize": "600x960"])
            app.typeKey(.downArrow, modifierFlags: [])
            app.typeKey(.end, modifierFlags: [])
            keep("library-states-\(look)-end")
            app.terminate()
        }
        let pictures: [(String, String, [String: String])] = [
            ("library-many", "many", ["RehearsalSize": "560x640"]), ("library-one", "one", ["RehearsalSize": "560x640"]),
            ("library-empty", "empty", ["RehearsalSize": "560x640"]), ("library-empty-narrow", "empty", ["RehearsalSize": "320x400"]),
            ("library-titles", "titles", ["RehearsalSize": "560x640"]), ("library-narrow", "every state", ["RehearsalSize": "320x900"]),
            ("library-large", "every state", ["RehearsalSize": "560x960", "TextSize": "31", "RehearsalLook": "dark"]),
            ("library-titles-large", "titles", ["RehearsalSize": "420x960", "TextSize": "31"]),
        ]
        for (name, library, more) in pictures {
            picture(name, library, more)
            app.terminate()
        }
    }

    func testPicturesWithMoreContrast() throws {
        try XCTSkipUnless(NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast, "Increase contrast is off")
        for look in ["light", "dark"] {
            launch("library contrast", ["RehearsalLibrary": "every state", "RehearsalLook": look, "RehearsalSize": "600x960"])
            app.typeKey(.downArrow, modifierFlags: [])
            keep("library-contrast-\(look)")
            app.terminate()
        }
    }
}
