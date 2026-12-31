import AppKit
import InventedText
import ProjectModel
import ProjectSession
import Testing
@testable import ProjectEditor

/// Selected words that leave the page to wait as a scene of their own.
@Suite("Setting words loose on the page", .serialized) @MainActor
struct LooseSceneTests {
    private let bench: Bench
    private var page: WritingView { bench.page }

    init() throws {
        bench = try Bench()
        bench.type("One. Two. Three.")
    }

    private var words: String { bench.text.trimmingCharacters(in: .newlines) }

    @Test("The caret stands where the words were, and one undo brings words and selection back")
    func command() {
        bench.select(3)
        #expect(!bench.editor.canSetLoose)
        page.setSelectedRange(NSRange(location: 5, length: 4))
        #expect(bench.editor.canSetLoose)
        let holders = bench.editor.setLoose()
        #expect(words == "One. Three." && page.selectedRange() == NSRange(location: 5, length: 0))
        #expect(holders.compactMap { bench.session.project.sections[$0]?.plainText } == ["Two.\n"])
        #expect(bench.session.undoName == "Set as loose scene")
        bench.check()
        #expect(bench.session.undo())
        #expect(words == "One. Two. Three." && page.selectedRange() == NSRange(location: 5, length: 4))
        #expect(bench.session.project.outline[.unplaced].isEmpty)
        bench.check()
    }

    @Test("After a drag AppKit deletes nothing more")
    func dragged() {
        page.setSelectedRange(NSRange(location: 5, length: 4))
        #expect(bench.editor.setDraggedLoose().count == 1)
        page.setSelectedRange(NSRange(location: 0, length: 4))
        page.draggingSession(NSDraggingSession(), endedAt: .zero, operation: .move)
        #expect(words == "One. Three." && !page.isDragDone)
        bench.check()
    }

    @Test("Words that nobody took stay, and stay selected")
    func failed() {
        let place = NSRange(location: 5, length: 4), undo = bench.session.undoName
        page.setSelectedRange(place)
        page.draggingSession(NSDraggingSession(), endedAt: .zero, operation: [])
        #expect(words == "One. Two. Three." && page.selectedRange() == place)
        // Nothing is selected any more, so there is nothing to set loose, whatever AppKit says became of the drag.
        bench.select(3)
        #expect(bench.editor.setDraggedLoose().isEmpty)
        page.draggingSession(NSDraggingSession(), endedAt: .zero, operation: .move)
        #expect(words == "One. Two. Three." && bench.session.undoName == undo && bench.session.project.outline[.unplaced].isEmpty)
        bench.check()
    }
}
