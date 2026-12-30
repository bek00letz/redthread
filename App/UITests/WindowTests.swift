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
        var values = ["RehearsalFolder": folder, "RehearsalSize": "1080x760"]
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
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.02)).hover()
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
        // The system draws the icon in this panel in its own time.
        Thread.sleep(forTimeInterval: 3)
        keep("closing-without-a-name")
        print("SHEET \(app.windows.firstMatch.sheets.firstMatch.images.allElementsBoundByIndex.map(\.frame))")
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

    /// A narrow window takes room from the sidebar and gives it back.
    func testSidebarGetsItsWidthBack() {
        launch("sidebar", ["RehearsalSample": "novel", "RehearsalSize": "900x600"])
        let window = app.windows.firstMatch, sidebar = app.outlines.firstMatch
        let before = sidebar.frame.width
        func drag(by change: CGFloat) {
            let edge = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -1, dy: 0))
            edge.press(
                forDuration: 0.3, thenDragTo: edge.withOffset(CGVector(dx: change, dy: 0)),
                withVelocity: .slow, thenHoldForDuration: 0.3
            )
        }
        drag(by: -360)
        XCTAssertLessThan(window.frame.width, 700)
        drag(by: 360)
        XCTAssertGreaterThan(window.frame.width, 800)
        XCTAssertEqual(sidebar.frame.width, before, accuracy: 1)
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
