import XCTest

/// Adding a model, the question before a book is sent, and taking it back. The service is invented (`RehearsedService`) and is
/// only in builds for testing: nothing here goes online or near the keychain, and every word of the book is made up.
final class ModelTests: AppTestCase {
    private var window: XCUIElement { app.windows.firstMatch }
    private var list: XCUIElement { window.tables["PeopleAndPlaces"].firstMatch }
    /// "Read 3 chapters", above the list of people.
    private var read: XCUIElement { button("Read ") }
    private var change: XCUIElement { anything("Change who reads") }
    private var notNow: XCUIElement { app.sheets.buttons["Not now"].firstMatch }
    private var sendAndRead: XCUIElement { app.sheets.buttons["Send and read"].firstMatch }

    /// SwiftUI gives some of its words as a label, some as a title and some as a value.
    private func begins(_ words: String) -> NSPredicate { NSPredicate(format: "label BEGINSWITH %@ OR title BEGINSWITH %@ OR value BEGINSWITH %@", words, words, words) }
    private func button(_ words: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ OR title BEGINSWITH %@", words, words)).firstMatch }
    /// Two lines that belong together are one element for VoiceOver, and that isn't always a plain text.
    private func words(_ words: String) -> XCUIElement { app.windows.descendants(matching: .any).matching(begins(words)).firstMatch }
    private func anything(_ label: String) -> XCUIElement {
        app.windows.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR title == %@", label, label)).firstMatch
    }

    private func launchWithBook(_ folder: String, canAdd: Bool = true) {
        launch(folder, ["RehearsalSample": "cast"].merging(canAdd ? ["RehearsalModels": "yes"] : [:]) { $1 })
    }

    private func showList() {
        app.typeKey("c", modifierFlags: [.command, .control])
        assertComes(list, "The list of people")
    }

    private func showSettings() {
        app.typeKey(",", modifierFlags: .command)
        let tab = app.toolbars.descendants(matching: .any).matching(NSPredicate(format: "label == 'Models' OR title == 'Models'")).firstMatch
        assertComes(tab, "The page about models")
        tab.click()
        assertComes(button("Add a model…"), "The button that adds one")
    }

    private func closeSettings() {
        app.typeKey("w", modifierFlags: .command)
        assertGoes(button("Add a model…"), "The settings")
    }

    /// As far as the field for the key, which has the keyboard already.
    private func begin(_ service: String) {
        button("Add a model…").click()
        assertComes(button(service), "\(service) in the list of services")
        button(service).click()
        assertComes(app.secureTextFields.firstMatch, "The field for the key")
        // The page has come in, and with it the keyboard.
        Thread.sleep(forTimeInterval: 0.5)
    }

    /// From the settings and back to the book, with the keyboard alone once a service is chosen.
    private func addAModel() {
        showSettings()
        begin("Anthropic")
        app.typeText("invented-key")
        XCTAssertFalse(words("It works").exists, "The key was tried before anybody said so")
        app.typeKey(.return, modifierFlags: [])
        assertComes(words("It works"), "What the try-out says")
        wait("It can be added") { self.app.sheets.buttons["Add"].firstMatch.isEnabled }
        app.typeKey(.return, modifierFlags: [])
        assertGoes(app.sheets.firstMatch, "The page that adds a model")
        assertComes(words("For everything"), "What the model does")
        closeSettings()
    }

    /// The question has come, and yes was pressed.
    private func agree() {
        read.click()
        assertComes(sendAndRead, "The question before the book is sent")
        sendAndRead.click()
        assertGoes(sendAndRead, "The question")
        assertGoes(read, "The button that reads, because all is read,")
    }

    func testWhoeverNeverAddsAModelSeesNothingNew() {
        launchWithBook("models none", canAdd: false)
        showList()
        XCTAssertFalse(change.exists || read.exists, "Something about models is above the list")
        app.typeKey(",", modifierFlags: .command)
        assertComes(app.radioButtons["Look it over first"].firstMatch, "The settings open on the page they always had")
        app.typeKey("w", modifierFlags: .command)
        showSettings()
        assertComes(words("Your book is read on this Mac"), "What it says to them")
        XCTAssertFalse(words("For everything").exists || words("Books that ").exists)
    }

    func testAModelIsAddedAndAsksBeforeTheBookIsSent() {
        launchWithBook("models yes")
        addAModel()
        showList()
        assertComes(change, "Who reads")
        assertComes(words("Read by Lamp 2"), "Its name")
        assertComes(read, "The button that reads")
        keep("model-strip")
        read.click()
        assertComes(sendAndRead, "The question before the book is sent")
        assertComes(words("Send “"), "What is asked")
        keep("model-question")
        // Nobody sends a book by hurrying through a sheet.
        app.typeKey(.return, modifierFlags: [])
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertTrue(sendAndRead.exists, "Return said yes")
        sendAndRead.click()
        assertGoes(sendAndRead, "The question")
        assertGoes(read, "The button that reads, because all is read,")
        showSettings()
        assertComes(words("To Anthropic, "), "How much was sent")
        keep("model-settings")
        button("What was sent of").click()
        assertComes(app.sheets.buttons["Done"].firstMatch, "The list of what was sent")
        app.typeKey(.escape, modifierFlags: [])
        assertGoes(app.sheets.firstMatch, "The list of what was sent")
    }

    func testNotNowSendsNothing() {
        launchWithBook("models not now")
        addAModel()
        showList()
        assertComes(read, "The button that reads")
        read.click()
        assertComes(notNow, "The question")
        notNow.click()
        assertGoes(notNow, "The question")
        assertComes(read, "It can still be read later")
        read.click()
        assertComes(notNow, "The question again")
        app.typeKey(.escape, modifierFlags: [])
        assertGoes(notNow, "The question")
        showSettings()
        XCTAssertFalse(button("What was sent of").waitForExistence(timeout: 2), "Something is in the list")
    }

    func testAYesIsTakenBack() {
        launchWithBook("models back")
        addAModel()
        showList()
        assertComes(read, "The button that reads")
        agree()
        showSettings()
        assertComes(button("Stop sending"), "The button that takes it back")
        button("Stop sending").click()
        assertComes(words("No longer to Anthropic"), "That it goes there no longer")
        XCTAssertFalse(button("Stop sending").exists)
        closeSettings()
        // Something new to read, and the question comes again.
        page.click()
        app.typeText("Tobin Hale came back. ")
        wait("The page has the letters") { self.text.contains("Tobin Hale came back. ") }
        showList()
        assertComes(read, "The button for what is new")
        read.click()
        assertComes(sendAndRead, "The question, because the yes was taken back,")
    }

    func testAnotherOneIsChosenWhereTheReadingIs() {
        launchWithBook("models change")
        addAModel()
        showList()
        assertComes(change, "Who reads")
        change.click()
        choose(inOpenMenu: NSPredicate(format: "title BEGINSWITH 'Names'"), "Names")
        choose(inOpenMenu: NSPredicate(format: "title BEGINSWITH 'No model'"), "No model")
        assertComes(words("Names by plain rules, ties by Lamp 2"), "Who does what now")
    }

    func testAKeyThatIsWrongIsSaidAndAddsNothing() {
        launchWithBook("models wrong")
        showSettings()
        begin("OpenAI")
        app.typeText("sk-ant-invented")
        assertComes(words("This is a key for Anthropic"), "Whose key it is")
        XCTAssertFalse(app.sheets.buttons["Check"].firstMatch.isEnabled, "It could be sent all the same")
        app.typeKey("a", modifierFlags: .command)
        app.typeText("wrong")
        app.typeKey(.return, modifierFlags: [])
        assertComes(words("That didn’t work"), "What went wrong")
        XCTAssertFalse(app.sheets.buttons["Add"].exists)
        keep("model-key-wrong")
        app.typeKey(.escape, modifierFlags: [])
        assertGoes(app.sheets.firstMatch, "The page that adds a model")
        assertComes(words("Your book is read on this Mac"), "Nothing was added")
    }

    func testRemovingTheLastModelLeavesNothingOfIt() {
        launchWithBook("models remove")
        addAModel()
        showList()
        assertComes(read, "The button that reads")
        agree()
        showSettings()
        anything("More for Lamp 2").click()
        choose(inOpenMenu: "Remove…")
        assertComes(app.sheets.buttons["Remove"].firstMatch, "The question whether to remove it")
        app.sheets.buttons["Remove"].firstMatch.click()
        assertComes(words("Your book is read on this Mac"), "How it was before")
        assertComes(words("No longer to Anthropic"), "What was sent, and that no more goes")
        closeSettings()
        wait("Nothing about models is above the list") { !self.change.exists && !self.read.exists }
    }

    // MARK: The keyboard alone

    /// Tab goes from button to button only where "Keyboard navigation" is on in System Settings. app.yml switches it on and
    /// runs this one by itself.
    func testWithTheKeyboardAlone() throws {
        try XCTSkipUnless(UserDefaults.standard.integer(forKey: "AppleKeyboardUIMode") & 2 != 0, "Keyboard navigation is off on this Mac")
        launchWithBook("models keyboard")
        showSettings()
        press(button("Add a model…"), "The button that adds one")
        assertComes(button("Anthropic"), "The services")
        press(button("Anthropic"), "The first service")
        assertComes(app.secureTextFields.firstMatch, "The field for the key")
        Thread.sleep(forTimeInterval: 0.5)
        app.typeText("invented-key")
        app.typeKey(.return, modifierFlags: [])
        wait("It can be added") { self.app.sheets.buttons["Add"].firstMatch.exists && self.app.sheets.buttons["Add"].firstMatch.isEnabled }
        app.typeKey(.return, modifierFlags: [])
        assertGoes(app.sheets.firstMatch, "The page that adds a model")
        closeSettings()
        showList()
        assertComes(read, "The button that reads")
        press(read, "The button that reads")
        assertComes(sendAndRead, "The question")
        press(sendAndRead, "The yes")
        assertGoes(sendAndRead, "The question")
        assertGoes(read, "The button that reads, because all is read,")
        showSettings()
        press(button("Stop sending"), "The button that takes the yes back")
        assertComes(words("No longer to Anthropic"), "That it goes there no longer")
    }

    /// Goes to a button with Tab and presses it with the space bar.
    private func press(_ element: XCUIElement, _ what: String, line: UInt = #line) {
        assertComes(element, what, line: line)
        for _ in 0..<30 {
            if element.value(forKey: "hasKeyboardFocus") as? Bool == true { return app.typeKey(.space, modifierFlags: []) }
            app.typeKey(.tab, modifierFlags: [])
        }
        XCTFail("Tab never comes to: \(what)", line: line)
    }
}
