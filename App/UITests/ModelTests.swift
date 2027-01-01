import XCTest

/// What every check with a model begins with. The service is invented (`RehearsedService`).
class ModelTestCase: AppTestCase {
    var window: XCUIElement { app.windows.firstMatch }
    var list: XCUIElement { window.tables["PeopleAndPlaces"].firstMatch }

    /// SwiftUI gives some of its words as a label, some as a title and some as a value.
    func has(_ words: String) -> NSPredicate { NSPredicate(format: "label CONTAINS %@ OR title CONTAINS %@ OR value CONTAINS %@", words, words, words) }
    func button(_ words: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ OR title BEGINSWITH %@", words, words)).firstMatch }
    /// Two lines that belong together are one element for VoiceOver, with both in its label. That isn't always a plain text.
    func words(_ words: String) -> XCUIElement { app.windows.descendants(matching: .any).matching(has(words)).firstMatch }
    func anything(_ label: String) -> XCUIElement {
        app.windows.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR title == %@", label, label)).firstMatch
    }

    func launchWithBook(_ folder: String, canAdd: Bool = true, _ more: [String: String] = [:]) {
        launch(folder, ["RehearsalSample": "cast"].merging(canAdd ? ["RehearsalModels": "yes"] : [:]) { $1 }.merging(more) { $1 })
    }

    func showList() {
        app.typeKey("c", modifierFlags: [.command, .control])
        assertComes(list, "The list of people")
    }

    func showSettings() {
        app.typeKey(",", modifierFlags: .command)
        let tab = app.toolbars.descendants(matching: .any).matching(NSPredicate(format: "label == 'Models' OR title == 'Models'")).firstMatch
        assertComes(tab, "The page about models")
        tab.click()
        assertComes(button("Add a model…"), "The button that adds one")
    }

    func closeSettings() {
        app.typeKey("w", modifierFlags: .command)
        assertGoes(button("Add a model…"), "The settings")
    }

    /// As far as the field for the key, which has the keyboard already.
    func begin(_ service: String) {
        button("Add a model…").click()
        assertComes(button(service), "\(service) in the list of services")
        button(service).click()
        assertComes(app.secureTextFields.firstMatch, "The field for the key")
        // The page has come in, and with it the keyboard.
        Thread.sleep(forTimeInterval: 0.5)
    }

    /// From the settings and back to the book, with the keyboard alone once a service is chosen.
    func addAModel() {
        showSettings()
        begin("Anthropic")
        type("invented-key")
        XCTAssertFalse(words("It works").exists, "The key was tried before anybody said so")
        app.typeKey(.return, modifierFlags: [])
        assertComes(words("It works"), "What the try-out says")
        wait("It can be added") { self.app.sheets.buttons["Add"].firstMatch.isEnabled }
        app.typeKey(.return, modifierFlags: [])
        assertGoes(app.sheets.firstMatch, "The page that adds a model")
        assertComes(words("For everything"), "What the model does")
        closeSettings()
        // From here on one step seldom needs the one before, and a round takes long. So all that is wrong is found in one.
        continueAfterFailure = true
    }

    /// Says what is wrong and goes on, because the steps after it still have something to tell.
    func note(_ isRight: Bool, _ what: String, line: UInt = #line) {
        let before = continueAfterFailure
        continueAfterFailure = true
        XCTAssertTrue(isRight, "\(what). \(whatIsThere)", line: line)
        continueAfterFailure = before
    }

    func isSoon(_ isTrue: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(4)
        while !isTrue(), Date() < end { Thread.sleep(forTimeInterval: 0.2) }
        return isTrue()
    }

    /// Types where the keyboard is, which has to be the field for the key.
    func type(_ key: String, line: UInt = #line) {
        let check = app.sheets.buttons["Check"].firstMatch
        app.typeText(key)
        if isSoon({ check.isEnabled }) { return }
        note(false, "What was typed didn't go into the field for the key", line: line)
        app.secureTextFields.firstMatch.click()
        app.typeText(key)
    }
}

/// Adding a model, the question before a book is sent, and taking it back. The service is invented (`RehearsedService`) and is
/// only in builds for testing: nothing here goes online or near the keychain, and every word of the book is made up.
final class ModelTests: ModelTestCase {
    /// "Read 3 chapters", above the list of people.
    private var read: XCUIElement { button("Read ") }
    private var change: XCUIElement { anything("Change who reads") }
    private var notNow: XCUIElement { app.sheets.buttons["Not now"].firstMatch }
    private var sendAndRead: XCUIElement { app.sheets.buttons["Send and read"].firstMatch }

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
        XCTAssertFalse(words("For everything").exists || words("Books that may").exists || words("Books that were").exists)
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
        if !sendAndRead.exists {
            note(read.exists, "Return said yes")
            note(false, "Return closed the question")
            read.click()
            assertComes(sendAndRead, "The question again")
        }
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
        // The menu behind it opens by itself.
        let names = app.menuItems.matching(NSPredicate(format: "title BEGINSWITH 'Names'"))
        func item() -> XCUIElement? { names.allElementsBoundByIndex.first { $0.frame.width > 0 && $0.isHittable } }
        wait("Names is in the menu") { item() != nil }
        item()?.hover()
        choose(inOpenMenu: NSPredicate(format: "title BEGINSWITH 'No model'"), "No model")
        assertComes(words("Names by plain rules, ties and facts by Lamp 2"), "Who does what now")
    }

    /// A model in a program on this Mac: no key, no question before reading, and its one that runs online says so.
    func testAModelOnThisMacIsAddedWithoutAKey() {
        launchWithBook("models on this mac")
        showSettings()
        button("Add a model…").click()
        assertComes(button("Ollama"), "Ollama in the list, found by itself")
        button("Ollama").click()
        assertComes(words("Runs on this Mac"), "What is known of the chosen one")
        note(!app.secureTextFields.firstMatch.exists, "No key is asked for")
        note(!words("It works").exists, "Nothing was loaded before Check")
        app.typeKey(.return, modifierFlags: [])
        assertComes(words("It works"), "What the try-out says")
        wait("It can be added") { self.app.sheets.buttons["Add"].firstMatch.isEnabled }
        app.typeKey(.return, modifierFlags: [])
        assertGoes(app.sheets.firstMatch, "The page that adds a model")
        assertComes(words("On this Mac, Ollama"), "Where it runs")
        closeSettings()
        showList()
        assertComes(words("Read by wick:8b"), "Who reads")
        note(!read.exists, "It reads by itself, so no button waits")
    }

    func testAKeyThatIsWrongIsSaidAndAddsNothing() {
        launchWithBook("models wrong")
        showSettings()
        begin("OpenAI")
        continueAfterFailure = true
        // Back and in again, and the field has the keyboard as before.
        app.sheets.buttons["Back"].firstMatch.click()
        assertComes(button("OpenAI"), "The services again")
        button("OpenAI").click()
        assertComes(app.secureTextFields.firstMatch, "The field for the key")
        Thread.sleep(forTimeInterval: 0.5)
        app.typeText("sk-ant-invented")
        if !isSoon({ words("This is a key for Anthropic").exists }) {
            note(false, "What was typed after Back didn't go into the field, or nobody said whose key it is")
            app.secureTextFields.firstMatch.click()
            app.typeText("sk-ant-invented")
        }
        XCTAssertFalse(app.sheets.buttons["Check"].firstMatch.isEnabled, "It could be sent all the same")
        app.typeKey("a", modifierFlags: .command)
        type("wrong")
        app.typeKey(.return, modifierFlags: [])
        assertComes(words("That didn’t work"), "What went wrong")
        XCTAssertFalse(app.sheets.buttons["Add"].exists)
        keep("model-key-wrong")
        // The wrong one is selected, so the next one takes its place.
        app.typeText("invented-key")
        app.typeKey(.return, modifierFlags: [])
        note(isSoon { words("It works").exists }, "Another key didn't take the place of the wrong one")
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
        type("invented-key")
        app.typeKey(.return, modifierFlags: [])
        wait("It can be added") { self.app.sheets.buttons["Add"].firstMatch.exists && self.app.sheets.buttons["Add"].firstMatch.isEnabled }
        app.typeKey(.return, modifierFlags: [])
        assertGoes(app.sheets.firstMatch, "The page that adds a model")
        closeSettings()
        continueAfterFailure = true
        showList()
        assertComes(read, "The button that reads")
        // It stands above the list, which has the keyboard.
        press(read, "The button that reads", isBefore: true)
        assertComes(sendAndRead, "The question")
        press(sendAndRead, "The yes")
        assertGoes(sendAndRead, "The question")
        assertGoes(read, "The button that reads, because all is read,")
        showSettings()
        press(button("Stop sending"), "The button that takes the yes back")
        assertComes(words("No longer to Anthropic"), "That it goes there no longer")
    }

    /// Goes to a button with Tab and presses it with the space bar.
    /// - Parameter isBefore: Shift and Tab lead there.
    private func press(_ element: XCUIElement, _ what: String, isBefore: Bool = false, line: UInt = #line) {
        assertComes(element, what, line: line)
        var ways: [String] = []
        for _ in 0..<12 {
            if element.value(forKey: "hasKeyboardFocus") as? Bool == true { return app.typeKey(.space, modifierFlags: []) }
            // On the page Tab would write.
            if page.exists, page.value(forKey: "hasKeyboardFocus") as? Bool == true {
                ways.append("the page")
                break
            }
            app.typeKey(.tab, modifierFlags: isBefore ? .shift : [])
            ways.append("Tab")
        }
        note(false, "Tab never comes to: \(what), after \(ways)", line: line)
        element.click()
    }
}
