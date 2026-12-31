import AppKit
import InventedText
import ProjectModel
import ProjectSession
import Testing
@testable import ProjectEditor

/// What the page tells the writing history. The rule is in docs/FORMAT.md, "Writing history".
@Suite("What counts as writing", .serialized) @MainActor
struct WhatCountsTests {
    private func written(_ bench: Bench) -> WordChange { bench.session.package.writing.words(on: bench.session.clock.today) }

    @Test("Typing, dictating, composing and deleting count")
    func writing() throws {
        let bench = try Bench()
        for letter in "The tide" { bench.type(String(letter)) }
        #expect(written(bench) == WordChange(added: 2))
        // Dictation hands over whole phrases, a paragraph break among them.
        bench.type(" went out.\nNobody saw it.")
        #expect(written(bench) == WordChange(added: 7))
        bench.page.insertNewline(nil)
        bench.compose("ni")
        bench.compose("nin")
        bench.type("nine")
        #expect(written(bench) == WordChange(added: 8))
        bench.select(0, 9)
        bench.page.deleteBackward(nil)
        #expect(written(bench) == WordChange(added: 8, removed: 2))
        bench.check()
        while bench.session.undo() {}
        #expect(bench.session.package.writing.isEmpty)
    }

    @Test("A whole chapter cut in one place and pasted in another leaves the day as it was")
    func moving() throws {
        let project = try InventedText.novel()
        let chapter = try #require(project.sections.values.first { $0.title == "The crossing" })
        let other = try #require(project.sections.values.first { $0.title == "A letter under the chair" })
        let bench = try Bench(project, section: chapter.id)
        bench.select(0)
        bench.type("Three new words. ")
        let before = written(bench)
        #expect(before == WordChange(added: 3))
        let length = bench.session.project.wordCount
        bench.page.selectAll(nil)
        bench.page.cut(nil)
        #expect(bench.session.project.wordCount < length - 100)
        #expect(written(bench) == before)
        bench.editor.show(other.id)
        bench.select(0)
        // Room of its own, so that no two words touch.
        bench.page.insertNewline(nil)
        bench.select(0)
        #expect(bench.page.readSelection(from: .ofTests))
        #expect(bench.session.project.wordCount == length)
        #expect(written(bench) == before)
        // Words from elsewhere, with their looks or without.
        bench.board.clearContents()
        bench.board.setString(" from another app ", forType: .string)
        #expect(bench.page.readSelection(from: bench.board, type: .string))
        bench.editor.pastePlain(from: bench.board)
        #expect(written(bench) == WordChange(added: 3, brought: 6))
        // The next words typed count again.
        bench.select(0)
        bench.type("Then more. ")
        #expect(written(bench) == WordChange(added: 5, brought: 6))
    }

    @Test("Words of the same book are never brought in, however they are pasted, and those of another book are")
    func ownWords() throws {
        let one = try Bench(), other = try Bench()
        one.type("Four words of one ")
        one.select(0, 17)
        #expect(one.editor.clipboard.written.allSatisfy { type in one.editor.write(type, to: one.board) })
        let before = written(one)
        one.select(0)
        #expect(one.page.readSelection(from: one.board))
        one.editor.pastePlain(from: one.board)
        // Dragged from one place to another.
        #expect(one.editor.dragged { one.page.readSelection(from: one.board) })
        #expect(written(one) == before)
        #expect(other.page.readSelection(from: one.board))
        #expect(written(other) == WordChange(brought: 4))
        #expect(other.editor.dragged { other.page.readSelection(from: one.board) })
        #expect(written(other).brought >= 7)
        while other.session.undo() {}
        #expect(other.session.package.writing.isEmpty)
    }

    @Test("Looks, scene breaks, titles and dragged words don't count")
    func commands() throws {
        let bench = try Bench()
        bench.type("One two three four")
        let before = written(bench)
        bench.select(4, 3)
        bench.page.toggleBold(nil)
        bench.editor.addSceneBreak()
        bench.session.endRun()
        #expect(bench.editor.dragged { bench.page.insertText("moved words ", replacementRange: NSRange(location: 0, length: 0)); return true })
        #expect(written(bench) == before)
        bench.check()
    }

    @Test("A footnote counts by the same rule")
    func footnote() throws {
        let sample = try InventedText.notesAndPictures()
        let section = try #require(sample.project.sections.values.first { $0.noteCount > 1 })
        let bench = try Bench(sample.project, section: section.id)
        let storage = bench.editor.storage
        var place: Int?
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, stop in
            if case .note? = (value as? PageElement)?.content { place = range.location; stop.pointee = true }
        }
        bench.select(try #require(place), 1)
        bench.page.insertNewline(nil)
        let note = try #require(bench.editor.note)
        for letter in " Two more" { note.page.insertText(String(letter), replacementRange: NSRange(location: NSNotFound, length: 0)) }
        #expect(written(bench) == WordChange(added: 2))
        note.page.selectAll(nil)
        note.page.cut(nil)
        #expect(written(bench) == WordChange(added: 2))
        note.pastePlain(from: .ofTests)
        #expect(written(bench) == WordChange(added: 2))
        note.page.setSelectedRange(NSRange(location: 0, length: 0))
        // From another app.
        NSPasteboard.ofTests.clearContents()
        NSPasteboard.ofTests.setString("three words more ", forType: .string)
        note.pastePlain(from: .ofTests)
        #expect(written(bench) == WordChange(added: 2, brought: 3))
        #expect(note.dragged { note.page.insertText("moved ", replacementRange: NSRange(location: 0, length: 0)); return true })
        #expect(written(bench) == WordChange(added: 2, brought: 3))
        note.page.insertText("typed ", replacementRange: NSRange(location: 0, length: 0))
        #expect(written(bench) == WordChange(added: 3, brought: 3))
    }
}
