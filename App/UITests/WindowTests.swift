import AppKit
import XCTest

/// The real, sandboxed app, used the way a person does. Every word is invented.
@MainActor
final class WindowTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
    }

    override func tearDown() async throws { app?.terminate() }

    private func launch(_ folder: String, fresh: Bool = true, _ more: [String: String] = [:]) {
        app = XCUIApplication()
        // The bars most people see. The machine these checks run on has no trackpad, and shows them all the time.
        var values = ["RehearsalFolder": folder, "RehearsalSize": "1080x760", "AppleShowScrollBars": "WhenScrolling"]
        if fresh { values["RehearsalStart"] = "fresh" }
        values.merge(more) { $1 }
        app.launchArguments = values.sorted { $0.key < $1.key }.flatMap { ["-\($0.key)", $0.value] }
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20))
    }

    private var page: XCUIElement { app.windows.firstMatch.textViews.firstMatch }
    private var text: String { page.value as? String ?? "" }

    private func keep(_ name: String) {
        // Nothing under the pointer shows its tip or its highlight.
        pointElsewhere()
        // Animations have ended and the caret is where it stays.
        Thread.sleep(forTimeInterval: 0.8)
        let picture = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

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
    }

    private var sidebar: XCUIElement { app.outlines.firstMatch }

    /// Moves the pointer off the sidebar and off everything that would react to it.
    private func pointElsewhere() {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.02)).hover()
    }

    private func wait(_ what: String, _ isTrue: () -> Bool, line: UInt = #line) {
        let end = Date().addingTimeInterval(8)
        while !isTrue(), Date() < end { Thread.sleep(forTimeInterval: 0.2) }
        XCTAssertTrue(isTrue(), what, line: line)
    }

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
            widths[choice] = sidebar.frame.width
            keep(choice == "Always" ? "scroll-bars-always" : "scroll-bars-when-scrolling")
            app.terminate()
        }
        // Bars that are always there take room from the list. The others lie on top of it.
        XCTAssertGreaterThan(widths["WhenScrolling"] ?? 0, (widths["Always"] ?? 0) + 5)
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
