import XCTest

/// Writing a screenplay or a play in the real window. What every key does is tested in Packages/ProjectCore, and how a line looks
/// in Packages/ProjectEditor.
final class ScriptTests: AppTestCase {
    private var window: XCUIElement { app.windows.firstMatch }
    private func kind(_ name: String) -> XCUIElement { window.radioButtons[name].firstMatch }
    private func isMarked(_ element: XCUIElement) -> Bool { (element.value as? NSNumber)?.intValue == 1 || element.value as? String == "1" }

    /// The line on the empty page, a scene from the first key to the last, and the page it becomes.
    func testAScreenplayFromAnEmptyPage() {
        launch("script")
        assertComes(kind("Screenplay"), "The line that asks what this will be")
        XCTAssertTrue(isMarked(kind("Novel")))
        keep("empty-page-novel")
        let place = kind("Novel").frame
        kind("Screenplay").click()
        wait("It is a screenplay") { self.isMarked(self.kind("Screenplay")) }
        XCTAssertEqual(kind("Novel").frame, place, "Nothing moves")
        keep("empty-page-screenplay")
        // The click left the keyboard on the page.
        app.typeText("int. kitchen - night\rRain on the window.\r")
        assertGoes(kind("Novel"), "The line that asked")
        app.typeKey(.tab, modifierFlags: [])
        app.typeText("Ansgar\rWho left the lamp on?\r")
        app.typeText("Ilse\r(quietly\rNobody.\r")
        // Ansgar spoke before Ilse, so the empty name offers him, and Tab takes that.
        app.typeKey(.tab, modifierFlags: [])
        app.typeText("\rSomebody did.")
        XCTAssertEqual(text, "int. kitchen - night\nRain on the window.\nAnsgar\nWho left the lamp on?\nIlse\nquietly\nNobody.\nAnsgar\nSomebody did.\n")
        keep("screenplay-page")
        app.typeKey("0", modifierFlags: [.command, .option])
        keep("screenplay-line-changed")
    }

    /// One item in the File menu says it at any time, and one undo takes it back.
    func testTheFileMenuChangesTheKindOfProject() {
        launch("kind", ["RehearsalSample": "novel"])
        let words = text
        XCTAssertFalse(kind("Screenplay").exists, "Only an empty page asks")
        choose("File", "Kind of project", "Stage play")
        app.menuBars.menuBarItems["Format"].click()
        wait("The styles of a play") { self.app.menuBars.menuItems["Setting"].exists }
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertEqual(text, words)
        app.typeKey("z", modifierFlags: .command)
        app.menuBars.menuBarItems["Format"].click()
        wait("The styles of a novel") { self.app.menuBars.menuItems["Quote"].exists }
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertEqual(text, words)
    }

    func testAScreenplayHasNoEBook() {
        launch("no ebook")
        choose("File", "Kind of project", "Screenplay")
        app.menuBars.menuBarItems["File"].click()
        app.menuBars.menuItems["Export"].firstMatch.hover()
        assertComes(app.menuBars.menuItems["PDF…"].firstMatch, "The way to a PDF")
        XCTAssertFalse(app.menuBars.menuItems["EPUB…"].firstMatch.isHittable)
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey(.escape, modifierFlags: [])
    }

    /// As far as the window that saves. A novel doesn't offer it.
    func testOnlyAScriptCanBecomeAFountainFile() {
        launch("fountain", ["RehearsalSample": "play"])
        choose("File", "Export", "Fountain…")
        let sheet = app.windows.firstMatch.sheets.firstMatch
        if sheet.buttons["Export anyway"].firstMatch.waitForExistence(timeout: 2) { sheet.buttons["Export anyway"].firstMatch.click() }
        assertComes(sheet.buttons["Export"].firstMatch, "The window that saves")
        keep("fountain-export")
        sheet.buttons["Cancel"].firstMatch.click()
        assertGoes(sheet, "The window that saves")
        choose("File", "Kind of project", "Novel")
        app.menuBars.menuBarItems["File"].click()
        app.menuBars.menuItems["Export"].firstMatch.hover()
        assertComes(app.menuBars.menuItems["PDF…"].firstMatch, "The way to a PDF")
        XCTAssertFalse(app.menuBars.menuItems["Fountain…"].firstMatch.isHittable)
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey(.escape, modifierFlags: [])
    }

    func testPicturesOfAPlay() {
        for look in ["light", "dark"] {
            launch("play \(look)", ["RehearsalSample": "play", "RehearsalLook": look])
            keep("play-page-\(look)")
            app.terminate()
        }
    }
}
