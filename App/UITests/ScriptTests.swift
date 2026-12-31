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

    /// Everything that lies on the page beside its words, as another program gets it. The page's own answer is tested in
    /// Packages/ProjectEditor, but macOS stands in between and may throw the whole list away, the title with it. So every case is
    /// read before anything fails, and each keeps the tree it was read from.
    /// What macOS doesn't give a test is the help and what is said with a line: the name in grey, and the dots of a new scene.
    func testWhatIsFoundOnThePage() {
        continueAfterFailure = true
        func begins(_ query: XCUIElementQuery, _ words: String) -> XCUIElement { query.matching(NSPredicate(format: "label BEGINSWITH %@", words)).firstMatch }
        func read(_ what: String, title: String, placeholder: String = "", kinds: Bool = false, others: [(String, XCUIElement)] = [], line: UInt = #line) {
            let tree = XCTAttachment(string: window.debugDescription)
            tree.name = "tree, \(what)"
            tree.lifetime = .keepAlways
            add(tree)
            XCTAssertTrue(begins(window.textFields, title).exists, "\(what): no title", line: line)
            XCTAssertEqual(page.placeholderValue ?? "", placeholder, "\(what): the words of an empty page", line: line)
            XCTAssertEqual(window.radioGroups["Kind of project"].firstMatch.exists, kinds, "\(what): the group of kinds", line: line)
            for name in ["Novel", "Screenplay", "Stage play"] {
                XCTAssertEqual(kind(name).exists, kinds, "\(what): \(name)", line: line)
                if kinds, kind(name).exists { XCTAssertEqual(isMarked(kind(name)), name == "Novel", "\(what): \(name) is chosen", line: line) }
            }
            for (name, element) in others { XCTAssertTrue(element.exists, "\(what): no \(name)", line: line) }
            // Two things in one place are one thing said twice.
            var places: [String: String] = [:]
            for thing in page.children(matching: .any).allElementsBoundByIndex {
                let place = "\(thing.frame)"
                if let other = places[place] { XCTFail("\(what): \(thing.label) stands where \(other) stands", line: line) }
                places[place] = thing.label
            }
        }

        // The title, the placeholder and the kinds.
        launch("found")
        read("an empty project", title: "Title of Chapter 1", placeholder: "Start writing", kinds: true)
        // The same page without the placeholder and the kinds.
        app.typeText("Fog.")
        wait("The first letters") { self.text.lowercased().hasPrefix("fog.") }
        read("a page with words", title: "Title of Chapter 1")
        // The placeholder without the kinds, so these three tell which of them is in the way.
        choose("Section", "New chapter")
        wait("The new chapter") { !self.text.lowercased().hasPrefix("fog.") }
        read("an empty chapter", title: "Title of Chapter 2", placeholder: "Start writing")
        app.terminate()

        // Footnotes and pictures are things of their own, and not views. The numbers count through the book, and the first is in the
        // chapter before.
        launch("found notes", ["RehearsalSample": "notes and pictures", "RehearsalSize": "1080x1000"])
        window.outlines.staticTexts["The chart"].firstMatch.click()
        wait("The chapter is open") { self.text.hasPrefix("The chart had been drawn") }
        read("notes and pictures", title: "Title of ", others: [
            ("first footnote", begins(window.buttons, "Footnote 2")), ("second footnote", begins(window.buttons, "Footnote 3")), ("picture", begins(window.images, "Picture")),
        ])
        app.terminate()

        launch("found play", ["RehearsalSample": "play"])
        read("a play", title: "Title of ")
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
