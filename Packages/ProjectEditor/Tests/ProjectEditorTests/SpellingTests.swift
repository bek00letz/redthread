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
        bench.session.names.words = ["Kamrik Vole", "Kamrik Vole’s"]
        #expect(marks(page) == ["wrnog"])
        check(page, wrong: ["wrnog", "Kamrik"])
        #expect(marks(page) == ["wrnog"])
        // Nothing changes under the hands of the author, not even for the better.
        bench.session.names.words = []
        check(page, wrong: ["wrnog", "Kamrik"])
        bench.type(" On.")
        bench.session.names.words = ["Kamrik"]
        #expect(marks(page) == ["wrnog", "Kamrik"])
        attention.turned()
        #expect(marks(page) == ["wrnog"])
    }

    @Test("While the author writes no name is looked up. What the book knows at the pause decides")
    func looksUpInThePause() {
        bench.session.names.words = ["Kamrik", "Kamrik’s", "Kamrik's"]
        bench.type(" Kamrik’s Orvane slept.")
        check(page, wrong: ["Kamrik’s", "Orvane"])
        // Said while the mark waits: the one is no name after all, and the other is one.
        bench.session.names.words = ["Orvane"]
        #expect(marks(page) == [])
        attention.turned()
        #expect(marks(page) == ["Kamrik’s"])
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
