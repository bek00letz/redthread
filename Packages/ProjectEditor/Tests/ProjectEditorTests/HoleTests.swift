import AppKit
import InventedText
import ProjectModel
import ProjectSession
import Testing
@testable import ProjectEditor

/// What the author leaves open in brackets, on the page.
@Suite("Holes on the page", .serialized) @MainActor
struct HoleTests {
    private let bench: Bench
    private var page: WritingView { bench.page }

    init() throws {
        bench = try Bench()
        bench.type("She wore [what coat] and left.")
    }

    private var words: String { bench.text.trimmingCharacters(in: .newlines) }
    private var chosen: String { (page.string as NSString).substring(with: page.selectedRange()) }

    /// A click, without the loop in which AppKit follows the button.
    private func press(_ position: Int) {
        let frame = page.frame(of: position), hole = page.holeToFill(at: NSPoint(x: frame.minX + 1, y: frame.midY))
        bench.select(position)
        page.offer(hole)
    }

    @Test("The closing bracket makes one. The caret stays, and what is typed after it looks like any other words")
    func typing() throws {
        bench.select(21)
        let before = page.selectedRange()
        bench.type("[")
        for letter in "why?" { bench.type(String(letter)) }
        #expect(bench.editor.holes == [9..<20])
        let places = (0..<26).map { page.frame(of: $0) }
        bench.type("]")
        #expect(bench.editor.holes == [9..<20, 21..<27])
        #expect(page.selectedRange() == NSRange(location: before.location + 6, length: 0))
        #expect((0..<26).map { page.frame(of: $0) } == places, "What is written stays where it is when it becomes a hole")
        bench.type(" x")
        bench.check()
        let color = bench.editor.storage.attribute(.foregroundColor, at: 28, effectiveRange: nil) as? NSColor
        #expect(color == PageColor.text)
        // One without its end is none.
        bench.select(20)
        page.deleteBackward(nil)
        #expect(bench.editor.holes.map(\.count) == [6])
        bench.check()
    }

    @Test("One click offers it for replacing, and one undo brings it back")
    func filling() {
        bench.select(0)
        press(12)
        #expect(chosen == "[what coat]")
        for letter in "an oilskin" { bench.type(String(letter)) }
        #expect(words == "She wore an oilskin and left." && bench.editor.holes.isEmpty)
        bench.check()
        #expect(bench.session.undo())
        #expect(words == "She wore [what coat] and left." && bench.editor.holes == [9..<20])
        bench.check()
    }

    @Test("A second click is in its words, and from then on a click only moves the caret")
    func itsOwnWords() {
        bench.select(0)
        press(12)
        press(12)
        #expect(page.selectedRange().length == 0 && page.selectedRange().location == 12)
        bench.type("x")
        #expect(bench.editor.holes.count == 1 && words.contains("[whxat"))
        press(16)
        #expect(page.selectedRange().length == 0)
        // Elsewhere, and back.
        press(3)
        #expect(page.selectedRange().length == 0)
        press(12)
        #expect(chosen == "[whxat coat]")
    }

    @Test("Not a hole is one undo, says so in the menu, and never gets onto letters typed beside it")
    func ordinary() throws {
        #expect(page.holeItems(at: 12).map(\.title) == ["Not a hole"] && page.holeItems(at: 3).isEmpty)
        page.answerAboutHole(page.holeItems(at: 12).first)
        #expect(bench.editor.holes.isEmpty && bench.session.undoName == "Not a hole")
        #expect(page.holeItems(at: 12).map(\.title) == ["This is a hole"])
        bench.check()
        for (position, text) in [(10, "x"), (9, "y"), (11, "[z")] {
            bench.select(position)
            bench.type(text)
            bench.check()
        }
        let marked = bench.current.blocks.flatMap(\.inlines).compactMap { inline in
            if case .text(let text, let marks) = inline, marks.styles.contains(.notAHole) { text.string } else { nil }
        }
        #expect(marked == ["["])
        for _ in 0..<4 { bench.session.undo() }
        #expect(bench.editor.holes == [9..<20])
        page.answerAboutHole(page.holeItems(at: 12).first)
        page.answerAboutHole(page.holeItems(at: 12).first)
        #expect(bench.editor.holes == [9..<20] && bench.session.undoName == "This is a hole")
    }

    @Test("Nothing in a hole is marked as misspelled")
    func spelling() {
        bench.session.attention.turned()
        page.setSpellingState(1, range: NSRange(location: 10, length: 4))
        #expect(page.layoutManager?.temporaryAttribute(.spellingState, atCharacterIndex: 10, effectiveRange: nil) as? Int ?? 0 == 0)
        page.setSpellingState(1, range: NSRange(location: 4, length: 4))
        #expect(page.layoutManager?.temporaryAttribute(.spellingState, atCharacterIndex: 4, effectiveRange: nil) as? Int == 1)
    }

    @Test("In a footnote too, with the same answer")
    func note() throws {
        let id = bench.current.id, note = FootnoteID(UUID())
        try bench.session.change("Footnote") { project, ids in
            let mark = Footnote(id: note, content: [TextBlock(id: BlockID(UUID()), text: "See [which letter]?")])
            try project.paste(Fragment(lines: [.init(inlines: [.footnote(mark)])]), replacing: 3..<3, in: id, ids: &ids)
            return nil
        }
        #expect(bench.editor.openNote(at: 3))
        let editor = try #require(bench.editor.note), view = editor.page
        #expect(editor.holes == [4..<18] && Set(bench.session.project.holes.map(\.words)) == ["what coat", "which letter"])
        view.answerAboutHole(view.holeItems(at: 6).first)
        #expect(editor.holes.isEmpty && bench.session.project.holes.map(\.words) == ["what coat"])
        #expect(view.holeItems(at: 6).map(\.title) == ["This is a hole"])
    }
}
