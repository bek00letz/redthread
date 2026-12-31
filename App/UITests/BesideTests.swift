import AppKit
import XCTest

/// Two pages side by side. Every word is invented.
final class BesideTests: AppTestCase {
    private let room = ["RehearsalSample": "novel", "RehearsalSize": "1300x760"]
    private var window: XCUIElement { app.windows.firstMatch }
    private func side(_ name: String) -> XCUIElement {
        window.textViews.matching(NSPredicate(format: "label ENDSWITH %@", ", \(name) page")).firstMatch
    }
    private var left: XCUIElement { side("left") }
    private var right: XCUIElement { side("right") }
    /// The one page, or whichever comes first.
    private var only: XCUIElement { window.textViews.matching(NSPredicate(format: "label BEGINSWITH %@", "Text of")).firstMatch }
    /// The button that closes a page.
    private func closing(_ name: String) -> XCUIElement {
        window.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Close \(name) page")).firstMatch
    }
    private func row(_ name: String) -> XCUIElement { app.outlines.staticTexts[name].firstMatch }
    private func words(_ page: XCUIElement) -> String { page.value as? String ?? "" }

    private func toggle() { app.typeKey("p", modifierFlags: [.command, .control]) }
    private func goAcross() { app.typeKey("p", modifierFlags: [.command, .option]) }
    /// Makes the window 800 points wide, or 1300 (`Rehearsal`).
    private func makeNarrow() { app.typeKey("8", modifierFlags: [.command, .option, .control]) }
    private func makeWide() { app.typeKey("0", modifierFlags: [.command, .option, .control]) }

    private func openLetter() {
        row("A letter under the chair").rightClick()
        app.menuItems["Open beside"].firstMatch.click()
        assertComes(right, "The second page")
    }

    // MARK: Opening

    func testOpeningBesideLeavesTheAuthorWhereTheyWrite() {
        launch("beside", room)
        app.typeText("Here. ")
        openLetter()
        XCTAssertTrue(right.label.contains("A letter under the chair"))
        app.typeText("And here. ")
        wait("The first page still has the keyboard") { self.words(self.left).contains("Here. And here. ") }
        XCTAssertFalse(words(right).contains("And here."))
        // A click takes the keyboard to the other page, and everything speaks of that one.
        right.click()
        app.typeText("Over there. ")
        wait("The other page has it") { self.words(self.right).contains("Over there. ") }
        app.typeKey("z", modifierFlags: .command)
        app.typeKey("z", modifierFlags: .command)
        wait("One undo for both, and it goes where the words were") { !self.words(self.left).contains("And here.") }
        app.typeText("Back. ")
        wait("The keyboard went along") { self.words(self.left).contains("Back. ") }
    }

    func testAClickWithOptionOpensBeside() {
        launch("beside option", room)
        XCUIElement.perform(withKeyModifiers: .option) { row("A letter under the chair").click() }
        assertComes(right, "The second page")
        XCTAssertTrue(right.label.contains("A letter under the chair"))
        app.typeText("Still here. ")
        wait("The keyboard stayed") { self.words(self.left).contains("Still here. ") }
        // The next one takes the place of the second page, not of the first.
        XCUIElement.perform(withKeyModifiers: .option) { row("The crossing").click() }
        wait("The same chapter is on both sides") { self.right.label.contains("The crossing") && self.left.label.contains("The crossing") }
        XCTAssertEqual(words(left), words(right))
    }

    func testDroppingARowOnThePage() {
        launch("beside drop", room)
        func drag(to x: Double) {
            // `press` is a finger, and moves no pointer.
            row("A letter under the chair").coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).click(
                forDuration: 0.4, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)),
                withVelocity: .slow, thenHoldForDuration: 0.3
            )
        }
        drag(to: 0.35)
        XCTAssertFalse(right.exists, "The left half is only on the way")
        drag(to: 0.85)
        assertComes(right, "The second page")
        XCTAssertTrue(right.label.contains("A letter under the chair"))
        app.menuBars.menuBarItems["Edit"].click()
        XCTAssertFalse(app.menuBars.menuItems["Undo"].firstMatch.isEnabled, "The chapter was moved")
        app.typeKey(.escape, modifierFlags: [])
        app.typeText("Still here. ")
        wait("The author's page has the keyboard, not the list") { self.words(self.left).contains("Still here. ") }
    }

    func testEverythingWithTheKeyboard() {
        launch("beside keys", room)
        app.typeText("One. ")
        toggle()
        assertComes(right, "The second page")
        wait("It begins with the same chapter") { self.words(self.left) == self.words(self.right) }
        goAcross()
        app.typeKey(.downArrow, modifierFlags: [.command, .option])
        // ⌥⌘↓ is the next chapter, on the page with the keyboard.
        wait("The right page went on") { self.right.label != self.left.label.replacingOccurrences(of: "left", with: "right") }
        app.typeText("Two. ")
        wait("It is written there") { self.words(self.right).contains("Two. ") && !self.words(self.left).contains("Two. ") }
        goAcross()
        app.typeText("Three. ")
        wait("And back") { self.words(self.left).contains("One. Three. ") }
        // From the list: the arrows look, and Option with Return puts the row beside.
        app.typeKey(.leftArrow, modifierFlags: [.command, .option])
        app.typeKey(.downArrow, modifierFlags: [])
        app.typeKey(.downArrow, modifierFlags: [])
        app.typeKey(.return, modifierFlags: .option)
        app.typeText("Four. ")
        wait("The left page is where it was") { self.words(self.left).contains("One. Three. Four. ") }
        toggle()
        assertGoes(right, "The second page")
        app.typeText("Five.")
        wait("Closing it changed nothing here") { self.words(self.only).contains("Four. Five.") }
    }

    // MARK: Closing

    func testClosingKeepsThePageTheAuthorIsIn() {
        launch("beside closing", room)
        openLetter()
        right.click()
        app.typeText("Mine. ")
        closing("left").click()
        assertGoes(left, "The left page")
        app.typeText("Still mine. ")
        wait("The author's page stayed") { self.words(self.only).contains("Mine. Still mine. ") }
        toggle()
        wait("The one that was closed is back, on its side") { self.left.exists && self.left.label.contains("The crossing") }
    }

    func testClosingTheAuthorsPageLeadsToWhereTheyWereInTheOther() {
        launch("beside closing mine", room)
        app.typeText("First. ")
        openLetter()
        let place = closing("right").frame
        right.click()
        app.typeText("Second. ")
        XCTAssertEqual(closing("right").frame, place, "The button moved")
        XCTAssertTrue(closing("left").exists, "Each page has its own")
        closing("right").click()
        assertGoes(right, "The page that was closed")
        app.typeText("Third. ")
        wait("The keyboard went on where it was in the other page") { self.words(self.only).contains("First. Third. ") }
        toggle()
        wait("The one that was closed is back, on its side") { self.right.exists && self.words(self.right).contains("Second. ") }
    }

    // MARK: Room

    func testTheSecondPageGoesAndComesWithTheRoom() {
        launch("beside room", room)
        openLetter()
        right.click()
        app.typeText("Here. ")
        makeNarrow()
        wait("Only the page with the keyboard is left") { !self.left.exists && self.words(self.only).contains("Here. ") }
        app.typeText("Narrow. ")
        // With room for one, the other takes its place.
        goAcross()
        wait("The other one is there") { self.only.label.contains("The crossing") }
        goAcross()
        makeWide()
        assertComes(left, "The left page, which has room again")
        wait("Nothing was lost") { self.words(self.right).contains("Here. Narrow. ") }
    }

    func testANarrowWindowSaysSo() {
        launch("beside narrow", room.merging(["RehearsalSize": "700x700"]) { $1 })
        let width = window.frame.width
        toggle()
        assertComes(window.staticTexts["A second page fits once the window is wider or the text is smaller."].firstMatch, "The reason")
        XCTAssertEqual(window.frame.width, width, "The window grew")
        app.typeText("Here. ")
        XCTAssertTrue(words(only).contains("Here. "))
        keep("beside-no-room")
        makeWide()
        assertComes(right, "The second page, once there is room")
    }

    func testThePanelsMakeRoom() {
        launch("beside panels", room.merging(["RehearsalSize": "1100x760"]) { $1 })
        app.typeKey("i", modifierFlags: [.command, .option])
        toggle()
        assertComes(right, "The second page")
        assertGoes(app.outlines.firstMatch, "The sidebar, for which there is no room")
        // Asked for, the sidebar is there, and the second page waits. The button and the menu know which it is.
        let button = window.toolbars.buttons["Sidebar"].firstMatch
        func assertMenuSays(_ words: String) {
            app.menuBars.menuBarItems["View"].click()
            assertComes(app.menuBars.menuItems[words].firstMatch, words)
            app.typeKey(.escape, modifierFlags: [])
        }
        assertMenuSays("Show sidebar")
        XCTAssertTrue(button.isEnabled, "The button is off")
        button.click()
        assertComes(app.outlines.firstMatch, "The sidebar")
        assertGoes(right, "The second page")
        assertMenuSays("Hide sidebar")
        button.click()
        assertComes(right, "The second page, again")
        assertMenuSays("Show sidebar")
    }

    // MARK: Lists

    func testAClickInAListLeadsToTheAuthorsPage() {
        launch("beside lists", room)
        openLetter()
        right.click()
        app.typeText(" Lantern.")
        row("The crossing").click()
        wait("The chapter is on the author's page") { self.right.label.contains("The crossing") && self.left.label.contains("The crossing") }
        app.typeText("Two. ")
        wait("The keyboard is there") { self.words(self.right).contains("Two. ") }
        choose("View", "Where was I?")
        let list = window.tables["Where was I?"].firstMatch
        assertComes(list, "The last scenes")
        let place = list.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Lantern.")).firstMatch
        assertComes(place, "The scene in the other chapter")
        place.click()
        wait("It is on the author's page") { self.words(self.right).contains("Lantern.") }
        app.typeText(" Three.")
        wait("And so is the keyboard") { self.words(self.right).contains("Lantern. Three.") }
        XCTAssertTrue(left.label.contains("The crossing"), "The other page stays as it is")
    }

    // MARK: What takes the writing's place for a while

    func testBothAreBackAfterOlderVersionsAndASearch() {
        launch("beside versions", room.merging(["RehearsalSample": "versions"]) { $1 })
        toggle()
        assertComes(right, "The second page")
        goAcross()
        app.typeKey(.downArrow, modifierFlags: [.command, .option])
        let before = [left.label, right.label]
        app.typeKey("v", modifierFlags: [.command, .control])
        let done = window.toolbars.buttons["Done"].firstMatch
        assertComes(done, "The older versions")
        XCTAssertFalse(left.exists)
        done.click()
        assertComes(left, "The left page")
        XCTAssertEqual([left.label, right.label], before)
        app.typeKey("f", modifierFlags: [.command, .shift])
        app.typeText("the")
        app.typeKey(.escape, modifierFlags: [])
        assertComes(right, "The right page, after a search")
        XCTAssertEqual([left.label, right.label], before)
    }

    func testAnotherLaunchHasBothPages() {
        launch("beside again", room)
        openLetter()
        right.click()
        app.typeText("Here. ")
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
        launch("beside again", fresh: false, ["RehearsalSize": "1300x760"])
        assertComes(right, "The second page")
        XCTAssertTrue(right.label.contains("A letter under the chair") && left.label.contains("The crossing"))
        app.typeText("And on. ")
        wait("The author is on the page they were on") { self.words(self.right).contains("Here. And on. ") }
    }

    /// The only chapter goes, and with it both pages. When it is back, so are they.
    func testBothPagesComeBackWithTheirChapter() {
        launch("beside gone", ["RehearsalSize": "1300x760"])
        app.typeText("The only words.")
        toggle()
        assertComes(right, "The second page")
        row("Chapter 1").rightClick()
        app.menuItems["Delete"].firstMatch.click()
        assertGoes(only, "The chapter")
        app.typeKey("z", modifierFlags: .command)
        assertComes(right, "The second page")
        wait("Both show the chapter") { self.words(self.left).contains("The only words.") && self.words(self.left) == self.words(self.right) }
    }

    // MARK: The same chapter twice

    /// Letters at random on both sides. Both pages have to agree at all times, and so does the file afterwards.
    func testWritingAtRandomInOneChapterOnBothSides() {
        launch("beside random", room)
        toggle()
        assertComes(right, "The second page")
        var seed: UInt64 = 20_261_231
        func next(_ count: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((seed >> 33) % UInt64(count))
        }
        let words = ["lamp ", "salt, ", "“tide” ", "é ", "rope", " "]
        for step in 0..<60 {
            switch next(9) {
            case 0, 1: goAcross()
            case 2: for _ in 0..<(1 + next(5)) { app.typeKey(.rightArrow, modifierFlags: .option) }
            case 3: app.typeKey(.downArrow, modifierFlags: [])
            case 4: app.typeKey(.delete, modifierFlags: [])
            case 5: app.typeKey("z", modifierFlags: .command)
            case 6: app.typeKey(.return, modifierFlags: [])
            default: app.typeText(words[next(words.count)])
            }
            if step % 10 == 9 { wait("The pages differ at step \(step)") { self.words(self.left) == self.words(self.right) } }
        }
        let written = self.words(left)
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
        launch("beside random", fresh: false, ["RehearsalSize": "1300x760"])
        assertComes(right, "The second page")
        XCTAssertEqual(self.words(left), written, "The project has something else than the pages had")
        XCTAssertEqual(self.words(right), written)
    }

    // MARK: How it looks, and who can use it

    func testAccessibilityAudit() throws {
        launch("beside audit", room)
        openLetter()
        XCTAssertTrue(closing("right").label.contains("A letter under the chair"), "The button has to say what it closes")
        XCTAssertTrue(closing("left").label.contains("The crossing"), "The button has to say what it closes")
        XCTAssertTrue(window.splitters["Between the pages"].firstMatch.exists, "The line has no name")
        for side in ["left", "right"] {
            let titles = window.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH %@ AND NOT label BEGINSWITH %@", ", \(side) page", "Text of"))
            XCTAssertTrue(titles.firstMatch.exists, "The title of the \(side) page can't be found")
        }
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .parentChild, .action]) { issue in
            print("AUDIT \(issue.auditType) \(issue.compactDescription) \(issue.element?.debugDescription.prefix(200) ?? "")")
            guard let element = issue.element else { return true }
            return [.window, .menuBar, .menuBarItem, .toolbar, .scrollBar, .splitter, .group, .splitGroup, .table].contains(element.elementType)
        }
    }

    private func pictures(_ name: String, _ more: [String: String]) {
        launch("beside \(name)", room.merging(more) { $1 })
        openLetter()
        keep("beside-\(name)")
        goAcross()
        app.typeKey("i", modifierFlags: [.command, .option])
        keep("beside-inspector-\(name)")
        app.terminate()
    }

    func testPictures() { for look in ["light", "dark"] { pictures(look, ["RehearsalLook": look]) } }

    func testPicturesWithMoreContrast() throws {
        try XCTSkipUnless(NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast, "Increase contrast is off")
        for look in ["light", "dark"] { pictures("contrast-\(look)", ["RehearsalLook": look]) }
    }
}
