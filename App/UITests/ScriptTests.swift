import XCTest

/// Writing a screenplay or a play in the real window. What every key does is tested in Packages/ProjectCore, and how a line looks
/// in Packages/ProjectEditor.
final class ScriptTests: AppTestCase {
    private var window: XCUIElement { app.windows.firstMatch }
    private func kind(_ name: String) -> XCUIElement { window.radioButtons[name].firstMatch }
    private func isMarked(_ element: XCUIElement) -> Bool { (element.value as? NSNumber)?.intValue == 1 || element.value as? String == "1" }

    /// The menu bar has items of the same name, and while a menu is closed they have no size.
    private func isInOpenMenu(_ title: String) -> Bool {
        app.menuBars.menuItems.matching(NSPredicate(format: "title == %@", title)).allElementsBoundByIndex.contains { $0.frame.width > 0 && $0.isHittable }
    }
    private func openExportMenu() {
        app.menuBars.menuBarItems["File"].click()
        app.menuBars.menuItems["Export"].firstMatch.hover()
        wait("The way to a PDF") { self.isInOpenMenu("PDF…") }
    }
    /// Reads as pages, finds these words as the page shows them, and goes back.
    private func assertPage(shows words: String, _ name: String, line: UInt = #line) {
        choose("View", "Read as pages")
        let page = window.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'ReadingPage' AND value CONTAINS %@", words)).firstMatch
        assertComes(page, "The page with \(words)", line: line)
        keep(name)
        app.typeKey(.escape, modifierFlags: [])
        assertGoes(page, "The pages", line: line)
    }
    /// macOS gives the first word of a line a capital, if the Mac is set to that.
    private func assertText(_ words: String, line: UInt = #line) { XCTAssertEqual(text.lowercased(), words.lowercased(), line: line) }

    /// The line on the empty page, a scene from the first key to the last, and the page it becomes.
    func testAScreenplayFromAnEmptyPage() {
        launch("script")
        assertComes(kind("Screenplay"), "The line that asks what this will be")
        XCTAssertTrue(isMarked(kind("Novel")))
        keep("empty-page-novel")
        let place = kind("Novel").frame
        // The line belongs to the page, so it goes with it and comes back with it.
        let board = window.layoutAreas["Pinboard"].firstMatch
        choose("View", "Pinboard")
        assertComes(board, "The board")
        assertGoes(kind("Novel"), "The line on the page behind the board")
        app.typeKey(.escape, modifierFlags: [])
        assertGoes(board, "The board")
        assertComes(kind("Novel"), "The line, as it was")
        XCTAssertEqual(kind("Novel").frame, place)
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
        assertText("int. kitchen - night\nRain on the window.\nAnsgar\nWho left the lamp on?\nIlse\nquietly\nNobody.\nAnsgar\nSomebody did.\n")
        keep("screenplay-page")
        app.typeKey("0", modifierFlags: [.command, .option])
        keep("screenplay-line-changed")
        assertPage(shows: "ANSGAR", "screenplay-read")
    }

    /// One item in the File menu says it at any time, and one undo takes it back.
    func testTheFileMenuChangesTheKindOfProject() {
        launch("kind", ["RehearsalSample": "novel"])
        let words = text
        XCTAssertFalse(kind("Screenplay").exists, "Only an empty page asks")
        choose("File", "Kind of project", "Stage play")
        app.menuBars.menuBarItems["Format"].click()
        wait("The styles of a play") { self.isInOpenMenu("Setting") }
        XCTAssertFalse(isInOpenMenu("Quote"))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertEqual(text, words)
        app.typeKey("z", modifierFlags: .command)
        app.menuBars.menuBarItems["Format"].click()
        wait("The styles of a novel") { self.isInOpenMenu("Quote") }
        XCTAssertFalse(isInOpenMenu("Setting"))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertEqual(text, words)
    }

    func testAScreenplayHasNoEBook() {
        launch("no ebook")
        choose("File", "Kind of project", "Screenplay")
        openExportMenu()
        XCTAssertFalse(isInOpenMenu("EPUB…"))
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey(.escape, modifierFlags: [])
    }

    /// As far as the window that saves. A novel doesn't offer it.
    func testOnlyAScriptCanBecomeAFountainFile() {
        launch("fountain", ["RehearsalSample": "play"])
        choose("File", "Export", "Fountain…")
        // The play has no holes, so nothing is asked before.
        let sheet = app.windows.firstMatch.sheets.firstMatch
        assertComes(sheet.buttons["Export"].firstMatch, "The window that saves")
        keep("fountain-export")
        sheet.buttons["Cancel"].firstMatch.click()
        assertGoes(sheet, "The window that saves")
        choose("File", "Kind of project", "Novel")
        openExportMenu()
        XCTAssertTrue(isInOpenMenu("EPUB…"))
        XCTAssertFalse(isInOpenMenu("Fountain…"))
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey(.escape, modifierFlags: [])
    }

    /// One row of the styles begins it, an empty line ends it, and only in between are there rows for everything else.
    func testAPageOfScriptInANovel() {
        launch("passage")
        app.typeText("She wrote it down.\r")
        choose("Format", "Script")
        app.typeText("int. kitchen - night\rRain on the window.\r")
        app.typeKey(.tab, modifierFlags: [])
        app.typeText("Ansgar\rWho left the lamp on?\r")
        app.menuBars.menuBarItems["Format"].click()
        wait("The rows of a script") { self.isInOpenMenu("Aside") && self.isInOpenMenu("Quote") }
        keepScreen("passage-styles")
        app.typeKey(.escape, modifierFlags: [])
        // An empty name, an empty action, and the text of the book again.
        app.typeText("\r\rShe read it twice.")
        assertText("She wrote it down.\nint. kitchen - night\nRain on the window.\nAnsgar\nWho left the lamp on?\nShe read it twice.\n")
        app.menuBars.menuBarItems["Format"].click()
        wait("The rows of a novel") { self.isInOpenMenu("Script") }
        XCTAssertFalse(isInOpenMenu("Aside"))
        app.typeKey(.escape, modifierFlags: [])
        keep("passage-page")
        assertPage(shows: "INT. KITCHEN - NIGHT", "passage-read")
        app.typeText(" And again.")
        wait("They write on where they were") { self.text.lowercased().contains("she read it twice. and again.") }
    }

    func testPicturesOfAPlay() {
        for look in ["light", "dark"] {
            launch("play \(look)", ["RehearsalSample": "play", "RehearsalLook": look])
            keep("play-page-\(look)")
            app.terminate()
        }
    }
}
