import AppKit
import InventedText
import ProjectModel
import ProjectSession
import Testing
@testable import ProjectEditor

/// The author's own notes about a scene, typed in a real view.
@Suite("In my head", .serialized) @MainActor
struct JottingTests {
    private let bench: Bench
    private let editor: JottingEditor
    private let window: NSWindow
    private let scenes: [NoteOwner]

    init() throws {
        let project = try InventedText.novel()
        let chapter = try #require(project.sections.values.first { $0.title == "The crossing" })
        bench = try Bench(project, section: chapter.id)
        scenes = chapter.scenes.map { .scene($0.id) }
        let bench = bench
        editor = JottingEditor(bench.session, clipboard: bench.editor.clipboard)
        editor.place = { bench.editor.selection }
        window = .forTest(NSSize(width: 270, height: 500))
        window.contentViewController = editor
        for key in [\NSTextView.isAutomaticQuoteSubstitutionEnabled, \.isAutomaticDashSubstitutionEnabled,
                    \.isAutomaticSpellingCorrectionEnabled, \.isAutomaticTextReplacementEnabled] {
            editor.page[keyPath: key] = false
        }
        editor.show(scenes[0], named: "Scene 1")
        window.makeFirstResponder(editor.page)
    }

    @Test("What is pasted here keeps the words of its notes, which can only be words here")
    func pastingNotes() throws {
        let sample = try InventedText.notesAndPictures()
        let other = try Bench(sample.project, section: sample.project.outline.all[1], pictures: sample.pictures)
        other.page.selectAll(nil)
        other.board.clearContents()
        #expect(other.page.writeSelection(to: other.board, types: other.page.writablePasteboardTypes))
        #expect(editor.page.readSelection(from: other.board, type: .string))
        #expect(note(0)?.contains("from memory [By whom, nobody has ever said.], and memory") == true)
        #expect(note(0)?.contains("[The crossing, as it was remembered.]") == true)
        #expect(note(0) == editor.page.string)
    }

    @Test("What the project refuses isn't on the page either, and the caret stays, typed, composed or pasted")
    func refused() async throws {
        type("Salt water")
        editor.page.setSelectedRange(NSRange(location: 2, length: 3))
        let books = [Departure.Book(session) { try await bench.session.saveUnnamed() }]
        #expect(await Departure.prepare(books).isEmpty)
        let before = session.project
        var said = 0
        editor.onLeftBehind = { _ in said += 1 }
        bench.board.clearContents()
        bench.board.setData(Data(#"{\rtf1\ansi pasted {\v hidden} words}"#.utf8), forType: .rtf)
        for step in ["paste", "drop", "letter", "compose"] {
            switch step {
            case "paste": _ = editor.page.readSelection(from: bench.board, type: .string)
            case "drop": #expect(!editor.page.onDrag { editor.page.readSelection(from: bench.board, type: .string) })
            case "letter": type("x")
            default: compose("に")
            }
            for _ in 0..<3 { await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } } }
            #expect(session.project == before && editor.page.string == "Salt water" && !editor.page.hasMarkedText(), "\(step)")
            #expect(editor.page.selectedRange() == NSRange(location: 2, length: 3) && said == 0, "\(step)")
        }
        Departure.stay(books)
        #expect(editor.page.readSelection(from: bench.board, type: .string))
        #expect(note(0) == editor.page.string && note(0)?.contains("pasted") == true && said == 1)
    }

    private var session: ProjectSession { bench.session }
    private func note(_ index: Int) -> String? { session.project.note(of: scenes[index])?.string }
    private func type(_ text: String) {
        for letter in text { editor.page.insertText(String(letter), replacementRange: NSRange(location: NSNotFound, length: 0)) }
    }
    private func compose(_ text: String) {
        editor.page.setMarkedText(
            text, selectedRange: NSRange(location: text.utf16.count, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0)
        )
    }

    @Test("What is typed is in the project at once, and is one undo")
    func typing() {
        let steps = session.history.past.count
        type("She already knows.\nThe door")
        #expect(note(0) == "She already knows.\nThe door")
        #expect(session.history.past.count == steps + 1)
        #expect(session.package.writing.isEmpty)
        editor.page.deleteBackward(nil)
        #expect(note(0) == "She already knows.\nThe doo")
        session.undo()
        #expect(note(0) == "" && editor.page.string.isEmpty)
        session.redo()
        #expect(note(0) == "She already knows.\nThe doo" && editor.page.string == note(0))
    }

    @Test("When the words change from elsewhere the caret stays between the same letters, and Undo shows what is different")
    func caret() throws {
        type("Mara has a map")
        func replace(_ words: String) throws { _ = try session.change("Rename everywhere") { project, _ in
            try project.setNote(ExactString(words), of: scenes[0])
            return nil
        } }
        try replace("Greta has a map")
        #expect(editor.page.string == "Greta has a map" && editor.page.selectedRange() == NSRange(location: 15, length: 0))
        session.undo()
        #expect(editor.page.string == "Mara has a map" && editor.page.selectedRange().location < 5)
        editor.page.setSelectedRange(NSRange(location: 0, length: 0))
        try replace("Greta has a map")
        #expect(editor.page.selectedRange().location == 0)
    }

    @Test("Each scene has its own, and what was typed stays with the one it was typed for")
    func follows() {
        type("first")
        editor.show(scenes[1], named: "Scene 2")
        #expect(editor.page.string.isEmpty)
        type("second")
        editor.show(scenes[0], named: "Scene 1")
        #expect(editor.page.string == "first")
        type(", more")
        #expect(note(0) == "first, more" && note(1) == "second")
        #expect(editor.page.accessibilityLabel() == "In my head, Scene 1")
    }

    @Test("Characters still being composed stay with their scene when the author moves on")
    func composing() {
        type("a")
        compose("´")
        compose("é")
        editor.show(scenes[1], named: "Scene 2")
        #expect(note(0) == "aé")
        #expect(note(1) == "")
        #expect(!editor.page.hasMarkedText())
        type("b")
        #expect(note(0) == "aé")
        #expect(note(1) == "b")
        // Composing is a part of the typing around it.
        editor.show(scenes[2], named: "Scene 3")
        let steps = session.history.past.count
        for step in ["に", "にほ", "日本"] { compose(step) }
        type("語")
        #expect(note(2) == "語", "The typed character stands for what was being composed")
        #expect(session.history.past.count == steps + 1)
    }

    @Test("Undo leads back to the scene the note belongs to")
    func undo() throws {
        let first = bench.current.position(of: try #require(bench.current.scenes[0].blocks.first).id)!
        let second = bench.current.position(of: try #require(bench.current.scenes[1].blocks.first).id)!
        bench.select(first)
        type("here")
        bench.select(second)
        editor.show(scenes[1], named: "Scene 2")
        session.undo()
        #expect(bench.editor.scene.map(NoteOwner.scene) == scenes[0])
        #expect(note(0) == "")
    }

    @Test("Cutting and pasting have their own names, bring plain words, and end lines as the Mac does")
    func clipboard() {
        type("one two")
        editor.page.setSelectedRange(NSRange(location: 3, length: 4))
        let steps = session.history.past.count
        // Pasted lines arrive this way, whatever program they are from.
        editor.page.insertText("\r\nthree\rfour", replacementRange: editor.page.selectedRange())
        #expect(note(0) == "one\nthree\nfour")
        #expect(session.history.past.count == steps + 1)
    }

    @Test("When the scene goes, its note goes along, and nothing more can be typed into it")
    func gone() throws {
        type("lost with it")
        guard case .scene(let scene) = scenes[0] else { return }
        try session.change("Delete scene") { project, ids in
            try project.deleteScene(scene, ids: &ids)
            return nil
        }
        #expect(!editor.page.isEditable)
        #expect(note(0) == nil)
        session.undo()
        #expect(editor.page.isEditable && editor.page.string == "lost with it")
        editor.show(nil, named: "")
        #expect(editor.page.string.isEmpty && !editor.page.isEditable && !editor.page.hint.isEmpty)
    }

    @Test("Notes of joined scenes are one text here, and Undo parts them again")
    func joined() throws {
        type("first")
        editor.show(scenes[1], named: "Scene 2")
        type("second")
        guard case .scene(let scene) = scenes[1] else { return }
        try session.change("Join") { project, _ in
            try project.joinSceneToPrevious(scene)
            return nil
        }
        editor.show(scenes[0], named: "Scene 1")
        #expect(editor.page.string == "first\n\nsecond")
        type(".")
        #expect(note(0) == "first\n\nsecond.")
        session.undo()
        session.undo()
        #expect(note(0) == "first" && note(1) == "second")
    }
}
