import AppKit
import InventedText
import ProjectModel
import ProjectSession
import Testing
@testable import ProjectEditor

/// Looking at a place is never a selection: whatever the app shows, the next letter replaces nothing.
@Suite("Looking at a place", .serialized) @MainActor
struct LookingTests {
    private let bench: Bench
    private let own: SectionID, another: SectionID

    init() throws {
        let project = try InventedText.long(chapters: 2, wordsPerChapter: 3000)
        own = project.outline.all[0]
        another = project.outline.all[1]
        bench = try Bench(project, section: own)
    }

    private func leaveForThePanel() { bench.window.makeFirstResponder(nil) }
    private func words(_ range: Range<Int>, in id: SectionID) throws -> String {
        (try #require(bench.session.project.sections[id]).plainText as NSString).substring(with: NSRange(range))
    }

    @Test("Looked at here or in another chapter, one place after the other, and then the author writes on where they were", arguments: [false, true])
    func looking(hadSelection: Bool) throws {
        bench.select(40, hadSelection ? 6 : 0)
        let caret = hadSelection ? 46 : 40, before = bench.session.project, top = bench.editor.scrollView.contentView.bounds.minY
        leaveForThePanel()
        for (id, range) in [(own, 9000..<9012), (another, 300..<310), (another, 8000..<8020), (own, 100..<105)] {
            bench.editor.look(at: .init(section: id, range: range))
            #expect(bench.editor.section == id)
            #expect(bench.editor.foundMarks.looked == range)
            #expect(bench.page.selectedRange().length == 0 || hadSelection)
            #expect(bench.page.visibleRect.contains(bench.page.frame(of: range.lowerBound)))
            #expect(bench.editor.place.section == own.description && bench.editor.place.selected == 0, "What is remembered is where they wrote")
        }
        bench.editor.focus()
        #expect(bench.editor.section == own && bench.page.selectedRange() == NSRange(location: caret, length: 0))
        #expect(bench.editor.foundMarks.isEmpty && bench.editor.home == nil)
        #expect(abs(bench.editor.scrollView.contentView.bounds.minY - top) < 1)
        bench.type("x")
        bench.check()
        #expect(bench.text.count == before.sections[own]!.plainText.count + 1, "It replaced nothing")
        #expect(bench.session.project.sections[another] == before.sections[another])
    }

    @Test("The keyboard comes back by itself, as after a panel closes, and it is the same")
    func byItself() throws {
        bench.select(40)
        leaveForThePanel()
        bench.editor.look(at: .init(section: another, range: 300..<310))
        bench.window.makeFirstResponder(bench.page)
        #expect(bench.editor.section == own && bench.page.selectedRange() == NSRange(location: 40, length: 0))
    }

    @Test("Words to change have the caret at their end, also when they were only looked at before")
    func changing() throws {
        bench.select(40)
        leaveForThePanel()
        let wanted = try words(300..<310, in: another)
        bench.editor.look(at: .init(section: another, range: 300..<310))
        bench.editor.write(after: .init(section: another, range: 300..<310))
        bench.editor.focus()
        #expect(bench.editor.section == another && bench.page.selectedRange() == NSRange(location: 310, length: 0))
        bench.type("x")
        #expect(try words(300..<311, in: another) == wanted + "x")
    }

    @Test("A command from a menu is about where the author wrote, not about what they look at")
    func commands() throws {
        bench.select(40)
        leaveForThePanel()
        bench.editor.look(at: .init(section: another, range: 300..<310))
        let before = bench.session.project
        #expect(bench.editor.selection == .init(section: own, range: 40..<40))
        bench.editor.addSceneBreak()
        #expect(bench.editor.section == own && bench.session.project.sections[another] == before.sections[another])
        #expect(bench.current.scenes.count == before.sections[own]!.scenes.count + 1)
    }

    @Test("Going to a chapter in the sidebar ends it, and the mark is gone")
    func going() throws {
        bench.select(40)
        leaveForThePanel()
        bench.editor.look(at: .init(section: another, range: 300..<310))
        bench.editor.show(another)
        bench.editor.focus()
        #expect(bench.editor.section == another && bench.editor.home == nil && bench.editor.foundMarks.isEmpty)
        #expect(bench.page.selectedRange().length == 0)
        bench.editor.show(own)
        #expect(bench.page.selectedRange() == NSRange(location: 40, length: 0))
    }

    @Test("In the title, the next letter goes behind what is there")
    func title() throws {
        try bench.session.change("Title") { project, _ in
            try project.updateSection(own) { $0.title = "Low water" }
            return nil
        }
        bench.editor.focusTitle()
        bench.editor.titleView.currentEditor()?.insertText("s")
        #expect(bench.current.title == "Low waters")
    }
}
