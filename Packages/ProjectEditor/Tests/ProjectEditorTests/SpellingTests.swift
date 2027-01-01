import AppKit
import InventedText
import ProjectModel
import ProjectSession
import Testing
@testable import ProjectEditor

/// Marks of spelling wait for a pause, leave the names of the book alone, and stay off once they are switched off.
@Suite("Spelling while writing", .serialized) @MainActor
struct SpellingTests {
    private let bench: Bench
    private var page: WritingView { bench.page }
    private var attention: WritingAttention { bench.session.attention }

    init() throws {
        bench = try Bench()
        bench.type("The wrnog ledger and Kamrik burned.")
        attention.turned()
    }

    private func marks(_ view: NSTextView) -> [String] {
        var found: [String] = [], position = 0
        let all = NSRange(location: 0, length: view.textStorage?.length ?? 0)
        while position < all.length {
            var here = NSRange()
            let mark = view.layoutManager?.temporaryAttribute(.spellingState, atCharacterIndex: position, longestEffectiveRange: &here, in: all) as? Int
            if let mark, mark != 0 { found.append((view.string as NSString).substring(with: here)) }
            position = max(here.upperBound, position + 1)
        }
        return found
    }

    /// What AppKit does with an answer of the spelling checker about all of the text. The checker itself doesn't look at a
    /// window that is not on the screen, and AppKit takes only answers to its own questions.
    private func check(_ view: NSTextView, wrong: [String], isClearing: Bool = false) {
        let words = view.string as NSString, all = NSRange(location: 0, length: words.length)
        view.handleTextCheckingResults(
            [], forRange: all, types: NSTextCheckingResult.CheckingType.spelling.rawValue, options: [:],
            orthography: .defaultOrthography(forLanguage: "en"), wordCount: 0
        )
        if isClearing { view.setSpellingState(0, range: all) }
        for word in wrong { view.setSpellingState(1, range: words.range(of: word)) }
    }

    @Test("No mark comes while the author writes. It comes with the pause, and one that was there stays")
    func waits() {
        check(page, wrong: ["wrnog"])
        #expect(marks(page) == ["wrnog"], "Nobody writes now")
        bench.type(" Anothr day.")
        check(page, wrong: ["wrnog", "Anothr"])
        #expect(marks(page) == ["wrnog"])
        // Taken away and put back in the same moment, as AppKit does it.
        check(page, wrong: ["wrnog", "Anothr"], isClearing: true)
        #expect(marks(page) == ["wrnog"])
        attention.turned()
        #expect(marks(page) == ["wrnog", "Anothr"])
    }

    @Test("A word that was put right before the pause gets no mark, and the mark of one that is put right goes at once")
    func putRight() {
        bench.type(" Anothr day.")
        check(page, wrong: ["wrnog", "Anothr"])
        check(page, wrong: ["wrnog"])
        attention.turned()
        #expect(marks(page) == ["wrnog"])
        bench.type(" On.")
        check(page, wrong: [], isClearing: true)
        #expect(marks(page) == [])
    }

    @Test("A name of the book is never marked, however it became known")
    func names() {
        check(page, wrong: ["wrnog", "Kamrik"])
        #expect(marks(page) == ["wrnog", "Kamrik"])
        bench.session.knownWords.names = ["Kamrik Vole"]
        #expect(marks(page) == ["wrnog"])
        check(page, wrong: ["wrnog", "Kamrik"])
        #expect(marks(page) == ["wrnog"])
        // Nothing changes under the hands of the author, not even for the better.
        bench.session.knownWords.names = []
        check(page, wrong: ["wrnog", "Kamrik"])
        bench.type(" On.")
        bench.session.knownWords.names = ["Kamrik"]
        #expect(marks(page) == ["wrnog", "Kamrik"])
        attention.turned()
        #expect(marks(page) == ["wrnog"])
    }

    @Test("While the author writes no name is looked up. What the book knows at the pause decides")
    func looksUpInThePause() {
        bench.session.knownWords.names = ["Kamrik"]
        bench.type(" Kamrik’s Orvane slept.")
        check(page, wrong: ["Kamrik’s", "Orvane"])
        // Said while the mark waits: the one is no name after all, and the other is one.
        bench.session.knownWords.names = ["Orvane"]
        #expect(marks(page) == [])
        attention.turned()
        #expect(marks(page) == ["Kamrik’s"])
    }

    /// What macOS does when the author chooses Ignore Spelling, in the menu of a right click or in the spelling panel.
    private func ignore(_ word: String, in view: CheckedView) {
        NSSpellChecker.shared.ignoreWord(word, inSpellDocumentWithTag: view.spellCheckerDocumentTag)
        view.keepIgnoredWords()
    }

    private func wayBack(_ word: String, in view: CheckedView) -> NSMenuItem? {
        view.itemToStopIgnoring(at: (view.string as NSString).range(of: word).location + 1)
    }

    @Test("A word the author ignores is the book's: its marks go everywhere at once, and every other page knows it")
    func ignoring() throws {
        bench.type(" Two vlenns and a vlenn’s nest.")
        attention.turned()
        let other = WritingView(frame: .zero)
        other.checks(for: bench.session)
        other.string = "The vlenn slept."
        check(page, wrong: ["wrnog", "vlenns", "vlenn’s"])
        check(other, wrong: ["vlenn"])
        #expect(marks(page) == ["wrnog", "vlenns", "vlenn’s"] && marks(other) == ["vlenn"])
        // Also while they write, for they are looking at it.
        bench.type(" On.")
        ignore("vlenn’s", in: page)
        #expect(bench.session.project.wordsSpelledRight == ["vlenn"] && bench.session.undoName == "Ignore spelling")
        #expect(marks(page) == ["wrnog"] && marks(other) == [])
        // Every view tells macOS the same words, and one that is made later does too.
        let later = WritingView(frame: .zero)
        later.checks(for: bench.session)
        for view in [page, other, later] as [CheckedView] {
            #expect(NSSpellChecker.shared.ignoredWords(inSpellDocumentWithTag: view.spellCheckerDocumentTag) == ["vlenn"])
        }
        // Nothing new is no step in Undo.
        let said = bench.session.project
        page.keepIgnoredWords()
        #expect(bench.session.project == said)
    }

    @Test("The spelling panel ignores for the book as well")
    func panel() {
        page.ignoreSpelling(NSTextField(string: "Kamrik"))
        #expect(bench.session.project.wordsSpelledRight == ["Kamrik"])
    }

    @Test("There is a way back on an ignored word only, and Undo is another")
    func wayBack() throws {
        #expect(wayBack("Kamrik", in: page) == nil)
        ignore("Kamrik", in: page)
        #expect(wayBack("wrnog", in: page) == nil)
        let item = try #require(wayBack("Kamrik", in: page)), action = try #require(item.action)
        #expect(item.title == "Stop ignoring spelling")
        _ = page.perform(action, with: item)
        #expect(bench.session.project.wordsSpelledRight == [] && wayBack("Kamrik", in: page) == nil)
        #expect(NSSpellChecker.shared.ignoredWords(inSpellDocumentWithTag: page.spellCheckerDocumentTag) ?? [] == [])
        check(page, wrong: ["Kamrik"])
        #expect(marks(page) == ["Kamrik"])
        bench.session.undo()
        #expect(marks(page) == [] && wayBack("Kamrik", in: page) != nil)
        // A name is right anyway, so there is nothing to take back.
        bench.session.knownWords.names = ["Kamrik Vole"]
        #expect(wayBack("Kamrik", in: page) == nil)
    }

    @Test("The menu of a right click ignores for the book, and then has the way back where that was")
    func menu() throws {
        check(page, wrong: ["Kamrik"])
        func menu() throws -> NSMenu {
            let word = (page.string as NSString).range(of: "Kamrik")
            let place = try #require(page.window).convertPoint(fromScreen: page.firstRect(forCharacterRange: word, actualRange: nil).center)
            let event = try #require(NSEvent.mouseEvent(
                with: .rightMouseDown, location: place, modifierFlags: [], timestamp: 0, windowNumber: page.window?.windowNumber ?? 0,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            ))
            return try #require(page.menu(for: event))
        }
        let before = try menu()
        let ignore = try #require(before.items.firstIndex { $0.action.map(NSStringFromSelector)?.contains("ignoreSpelling") == true })
        before.performActionForItem(at: ignore)
        #expect(bench.session.project.wordsSpelledRight == ["Kamrik"] && marks(page) == [])
        let after = try menu()
        #expect(after.items.first?.title == "Stop ignoring spelling" && after.items.dropFirst().first?.isSeparatorItem == true)
        after.performActionForItem(at: 0)
        #expect(bench.session.project.wordsSpelledRight == [])
    }

    @Test("A word with a hyphen is taken back whole")
    func wayBackWithHyphen() throws {
        bench.type(" The salt-vlenn slept.")
        ignore("salt-vlenn", in: page)
        #expect(wayBack("vlenn", in: page)?.representedObject as? String == "salt-vlenn")
    }

    @Test("Notes about a scene wait as well")
    func jotting() throws {
        let editor = JottingEditor(bench.session, clipboard: bench.editor.clipboard), window = NSWindow.forTest(NSSize(width: 270, height: 400))
        window.contentViewController = editor
        editor.show(.scene(try #require(bench.current.scenes.first).id), named: "Scene 1")
        editor.page.insertText("Anothr day", replacementRange: NSRange(location: NSNotFound, length: 0))
        check(editor.page, wrong: ["Anothr"])
        #expect(marks(editor.page) == [])
        attention.turned()
        #expect(marks(editor.page) == ["Anothr"])
    }

    @Test("What is switched off is off everywhere, for a page made later, and after the next start", arguments: TypingChoices.Choice.allCases)
    func choices(_ choice: TypingChoices.Choice) throws {
        let name = "typing-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let choices = TypingChoices(defaults), usual = choices[choice]
        func view(_ choices: TypingChoices) -> CheckedView {
            let view = WritingView(frame: .zero)
            view.choices = choices
            view.checks(for: bench.session)
            return view
        }
        let one = view(choices), other = view(choices)
        #expect(one[keyPath: choice.key] == usual)
        for expected in [!usual, usual, !usual] {
            switch choice {
            case .spelling: one.toggleContinuousSpellChecking(nil)
            case .grammar: one.toggleGrammarChecking(nil)
            case .corrections: one.toggleAutomaticSpellingCorrection(nil)
            case .quotes: one.toggleAutomaticQuoteSubstitution(nil)
            case .dashes: one.toggleAutomaticDashSubstitution(nil)
            case .replacements: one.toggleAutomaticTextReplacement(nil)
            }
            #expect(one[keyPath: choice.key] == expected && other[keyPath: choice.key] == expected)
            #expect(view(choices)[keyPath: choice.key] == expected)
            #expect(view(TypingChoices(defaults))[keyPath: choice.key] == expected, "The next start")
        }
        for untouched in TypingChoices.Choice.allCases where untouched != choice { #expect(choices[untouched] == untouched.usual) }
    }
}

extension NSRect {
    fileprivate var center: NSPoint { NSPoint(x: midX, y: midY) }
}
