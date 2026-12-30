import AppKit
import XCTest

/// Choosing another book, with real files in the app's own folder.
final class LibraryTests: AppTestCase {
    private var library: XCUIElement { app.windows["Library"] }
    private func label(_ text: String) -> XCUIElement { library.staticTexts[text].firstMatch }
    private func label(beginning text: String) -> XCUIElement {
        library.staticTexts.matching(NSPredicate(format: "value BEGINSWITH %@", text)).firstMatch
    }

    private func openLibrary() {
        app.typeKey("l", modifierFlags: [.command, .shift])
        XCTAssertTrue(library.waitForExistence(timeout: 10))
    }

    func testOpeningAProjectAndComingBackToTheList() {
        launch("library", ["RehearsalLibrary": "real", "RehearsalLook": "light"])
        // The app opens at the page. The library is one step away.
        XCTAssertFalse(library.exists)
        openLibrary()
        XCTAssertTrue(label("The Salt Ferry").waitForExistence(timeout: 10) && label("The Long Tide").exists)
        XCTAssertFalse(label(beginning: "You were in").exists, "Neither was ever opened here")
        keep("library")
        label("The Salt Ferry").click()
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(app.windows["The Salt Ferry"].waitForExistence(timeout: 10))
        XCTAssertTrue(library.waitForNonExistence(timeout: 5), "It has done its work")
        let ferry = app.windows["The Salt Ferry"], words = ferry.textViews.firstMatch
        XCTAssertTrue((words.value as? String ?? "").contains("flat-bottomed boat"))

        // What is written and where the author was both show in the list.
        ferry.outlines.staticTexts["A letter under the chair"].firstMatch.click()
        Thread.sleep(forTimeInterval: 0.5)
        app.typeText("One two three four five. ")
        app.typeKey("s", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 2)
        openLibrary()
        XCTAssertTrue(label("You were in “A letter under the chair”").waitForExistence(timeout: 10))
        keep("library-with-a-place")

        // Already open, it comes to the front, and there is still one window of it.
        label("The Salt Ferry").doubleClick()
        XCTAssertTrue(library.waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.windows.matching(NSPredicate(format: "title == 'The Salt Ferry'")).count, 1)
        XCTAssertTrue((words.value as? String ?? "").hasPrefix("One two three four five. "))
    }

    /// The system's own panel, as a person uses it.
    func testFindingAMissingFileAgain() {
        launch("library lost", ["RehearsalLibrary": "lost", "RehearsalLook": "light"])
        openLibrary()
        XCTAssertTrue(label(beginning: "It isn’t where it was.").waitForExistence(timeout: 10))
        XCTAssertTrue(label("The Salt Ferry").exists, "It keeps its row")
        keep("library-missing")
        func choose(_ name: String) {
            library.buttons["Find it… The Salt Ferry"].firstMatch.click()
            let panel = library.sheets.firstMatch
            XCTAssertTrue(panel.waitForExistence(timeout: 10))
            let file = panel.descendants(matching: .any).matching(
                NSPredicate(format: "value BEGINSWITH %@ OR label BEGINSWITH %@ OR title BEGINSWITH %@", name, name, name)
            ).firstMatch
            XCTAssertTrue(file.waitForExistence(timeout: 10), panel.debugDescription)
            file.click()
            panel.buttons["Choose"].firstMatch.click()
        }
        // Another project is not taken for it.
        choose("The Long Tide")
        let refusal = library.sheets.staticTexts["That’s another project"].firstMatch
        XCTAssertTrue(refusal.waitForExistence(timeout: 10))
        keep("library-another-project")
        library.sheets.buttons["OK"].firstMatch.click()
        XCTAssertTrue(label(beginning: "It isn’t where it was.").exists)

        choose("The Salt Ferry again")
        XCTAssertTrue(label(beginning: "It isn’t where it was.").waitForNonExistence(timeout: 10))
        label("The Salt Ferry").doubleClick()
        XCTAssertTrue(app.windows["The Salt Ferry again"].waitForExistence(timeout: 10))
    }

    /// Nothing to bring back but a file that is gone: the list says so, instead of an alert.
    func testAFileThatWasOpenAndIsGoneShowsInTheLibrary() {
        launch("library lost open", ["RehearsalLibrary": "lost and open"])
        XCTAssertTrue(library.waitForExistence(timeout: 10))
        XCTAssertTrue(label(beginning: "It isn’t where it was.").waitForExistence(timeout: 10))
        XCTAssertEqual(app.windows.count, 1)
        XCTAssertFalse(app.dialogs.firstMatch.exists)
    }

    func testTakingOffTheListAndTheTrash() {
        launch("library away", ["RehearsalLibrary": "real", "RehearsalLook": "light"])
        openLibrary()
        let tide = label("The Long Tide")
        XCTAssertTrue(tide.waitForExistence(timeout: 10))
        tide.rightClick()
        Thread.sleep(forTimeInterval: 0.6)
        keepScreen("library-menu")
        app.typeKey(.escape, modifierFlags: [])
        tide.click()
        app.typeKey(.delete, modifierFlags: [])
        XCTAssertTrue(tide.waitForNonExistence(timeout: 5))
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(tide.waitForExistence(timeout: 5), "Undo puts the row back")

        tide.click()
        app.typeKey(.delete, modifierFlags: .command)
        let sheet = library.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        keep("library-trash")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        XCTAssertTrue(tide.exists)
        app.typeKey(.delete, modifierFlags: .command)
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        sheet.buttons["Move to the Trash"].firstMatch.click()
        XCTAssertTrue(tide.waitForNonExistence(timeout: 10))
        XCTAssertTrue(label("The Salt Ferry").exists)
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
