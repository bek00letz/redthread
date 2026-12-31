import XCTest

/// The writing history behind the word count.
final class HistoryTests: AppTestCase {
    private var list: XCUIElement { app.popovers.outlines["WritingHistory"].firstMatch }
    private func row(_ label: String) -> XCUIElement {
        list.staticTexts.matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    private func open(_ folder: String, _ more: [String: String] = [:]) {
        launch(folder, ["RehearsalSample": "history"].merging(more) { $1 })
        choose("View", "Writing history")
        assertComes(list, "The writing history")
    }

    func testTheWayInFromTodayAndBack() {
        launch("history from today", ["RehearsalSample": "history"])
        choose("View", "Word count")
        let today = app.popovers.buttons["Today, 312 written"].firstMatch
        assertComes(today, "The word count")
        today.click()
        assertComes(list, "The writing history")
        XCTAssertTrue(row("Yesterday, 53 words written, 4,210 words brought in, 475 words deleted").exists)
        app.popovers.buttons["Back to the word count"].firstMatch.click()
        assertComes(today, "The word count")
        app.typeKey(.escape, modifierFlags: [])
        assertGoes(today, "The panel")
    }

    func testADayOpensToItsChaptersAndAChapterToItsPage() {
        open("history chapters")
        row("Yesterday, 53 words written, 4,210 words brought in, 475 words deleted").click()
        let bells = row("Chapter 4 · Three bells for the door, 12 words written, 4,210 words brought in, 95 words deleted")
        assertComes(bells, "The chapter")
        XCTAssertTrue(row("53 written, 4,210 brought in").exists)
        bells.click()
        assertGoes(list, "The panel")
        app.typeText("Here. ")
        wait("The chapter is there, and typing goes to it") { self.text.contains("Here. ") && self.text.contains("bells") }
    }

    func testWithTheKeyboardOnly() {
        open("history keyboard")
        app.typeKey(.downArrow, modifierFlags: [])
        app.typeKey(.downArrow, modifierFlags: [])
        app.typeKey(.rightArrow, modifierFlags: [])
        assertComes(row("Chapter 2 · A letter under the chair, 41 words written, 380 words deleted"), "The chapter")
        app.typeKey(.downArrow, modifierFlags: [])
        app.typeKey(.return, modifierFlags: [])
        assertGoes(list, "The panel")
        wait("The chapter is there") { self.page.exists && !self.text.isEmpty }
    }

    func testABookWithoutHistorySaysWhy() {
        for (sample, words, picture) in [
            (nil, "The days you write on are listed here.", "history-new"), ("novel", "came from elsewhere", "history-empty"),
        ] as [(String?, String, String)] {
            launch("history empty", sample.map { ["RehearsalSample": $0] } ?? [:])
            choose("View", "Writing history")
            let nothing = app.popovers.staticTexts["NothingWritten"].firstMatch
            assertComes(nothing, "The sentence")
            wait("It says: \(words)") { (nothing.value as? String ?? "").contains(words) }
            keepScreen(picture)
            app.terminate()
        }
    }

    func testPicturesOfTheHistory() {
        for look in ["light", "dark"] {
            for (size, sample) in [("1080x760", "history"), ("560x480", "long history")] {
                open("history \(look) \(size)", ["RehearsalLook": look, "RehearsalSize": size, "RehearsalSample": sample])
                if sample == "history" { row("Yesterday, 53 words written, 4,210 words brought in, 475 words deleted").click() }
                Thread.sleep(forTimeInterval: 0.8)
                keepScreen("history-\(look)-\(size)")
                app.terminate()
            }
        }
    }

    func testPicturesWithMoreContrast() throws {
        try XCTSkipUnless(NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast, "Increase contrast is off")
        for look in ["light", "dark"] {
            open("history contrast \(look)", ["RehearsalLook": look])
            row("Yesterday, 53 words written, 4,210 words brought in, 475 words deleted").click()
            Thread.sleep(forTimeInterval: 0.8)
            keepScreen("history-contrast-\(look)")
            app.terminate()
        }
    }
}
