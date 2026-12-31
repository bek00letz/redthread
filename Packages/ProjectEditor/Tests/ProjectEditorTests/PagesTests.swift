import AppKit
import InventedText
import ProjectModel
import ProjectSession
import Testing
@testable import ProjectEditor

/// Two pages side by side: what one of them does must not be felt on the other.
@Suite("Two pages", .serialized) @MainActor
struct PagesTests {
    static let wide = NSSize(width: 1300, height: 700)

    /// Two chapters of 6000 words, or the same one twice.
    private func bench(isSame: Bool = false, size: NSSize = wide) throws -> Bench {
        let project = try InventedText.long(chapters: 3, wordsPerChapter: 6000), all = project.outline.all
        return try Bench(project, section: all[0], size: size, beside: isSame ? all[0] : all[1])
    }

    /// Where a character is in the window, measured from the top.
    private func height(of position: Int, on editor: SectionEditor) -> CGFloat {
        let line = editor.layout.lineFragmentRect(forGlyphAt: editor.layout.glyphIndexForCharacter(at: position), effectiveRange: nil)
        return line.minY + editor.page.topMargin - editor.scrollView.contentView.bounds.minY
    }

    private func scroll(_ editor: SectionEditor, to position: Int) {
        editor.layout.ensureLayout(for: editor.page.textContainer!)
        editor.page.sizeToFit()
        let clip = editor.scrollView.contentView
        clip.scroll(to: NSPoint(x: 0, y: height(of: position, on: editor) + clip.bounds.minY - 100))
        editor.scrollView.reflectScrolledClipView(clip)
    }

    @Test("Typing above what is read on the other page does not move it, and is seen there at once")
    func readingStays() throws {
        let bench = try bench(isSame: true), other = try #require(bench.pages.other)
        scroll(other, to: 9000)
        let before = height(of: 9000, on: other)
        #expect(abs(before - 100) < 1)
        bench.select(20)
        for letter in "one more line " { bench.type(String(letter)) }
        bench.page.insertNewline(nil)
        bench.page.insertNewline(nil)
        bench.type("and another")
        #expect(abs(height(of: 9027, on: other) - before) < 1)
        // Taking it all away again brings back the same picture.
        while bench.session.history.past.count > 1, bench.session.undo() {}
        #expect(abs(height(of: 9000, on: other) - before) < 1)
        bench.check()
    }

    @Test("Letters typed on one side leave the caret and the selection of the other on the same words")
    func otherCaret() throws {
        let bench = try bench(isSame: true), other = try #require(bench.pages.other)
        other.page.setSelectedRange(NSRange(location: 60, length: 5))
        let words = (other.storage.string as NSString).substring(with: other.page.selectedRange())
        bench.select(10)
        bench.type("lamp ")
        #expect((other.storage.string as NSString).substring(with: other.page.selectedRange()) == words)
        #expect(other.page.selectedRange() == NSRange(location: 65, length: 5))
        #expect(bench.page.selectedRange() == NSRange(location: 15, length: 0))
        bench.check()
    }

    @Test("Undo goes to the page the change was made on, and the other stays where it is")
    func undo() throws {
        let bench = try bench(), left = bench.editor, right = try #require(bench.pages.other)
        var turns = 0
        bench.pages.onTurn = { turns += 1 }
        bench.type("Here. ")
        bench.window.makeFirstResponder(right.page)
        bench.pages.keyboardMoved(to: right.page)
        #expect(bench.editor === right && bench.pages.other === left && turns == 1)
        bench.select(0)
        bench.type("There. ")
        bench.session.undo()
        #expect(bench.editor === right)
        #expect(right.section != left.section)
        bench.session.undo()
        #expect(bench.editor === left && turns == 2)
        #expect(bench.window.firstResponder === left.page)
        #expect(right.section == bench.session.project.outline.all[1])
        bench.session.redo()
        bench.session.redo()
        #expect(bench.editor === right)
        bench.check()
    }

    @Test("Undo in a chapter neither page shows takes only the page with the keyboard there")
    func undoElsewhere() throws {
        let bench = try bench(), all = bench.session.project.outline.all
        bench.editor.show(all[2])
        bench.type("Far away. ")
        bench.editor.show(all[0])
        bench.session.undo()
        #expect(bench.editor.section == all[2] && bench.pages.other?.section == all[1])
        bench.check()
    }

    @Test("When the other page's chapter is deleted, it shows the nearest one, and nobody's place changes here")
    func deleted() throws {
        let bench = try bench(), all = bench.session.project.outline.all
        let item = ContentsItem.ID.section(all[1])
        func find(_ items: [ContentsItem]) -> ContentsItem? {
            for each in items { if each.id == item { return each } else if let inside = find(each.children) { return inside } }
            return nil
        }
        let found = try #require(find(Contents(bench.session.project).zones))
        try bench.session.delete(found, at: bench.editor.selection)
        #expect(bench.editor.section == all[0])
        #expect(bench.pages.other.map { $0.section != all[1] } == true)
        bench.check()
    }

    @Test("The words stay where they are while the second page comes and goes", arguments: [0, 9000])
    func comingAndGoing(_ caret: Int) throws {
        let bench = try bench(size: PagesTests.wide), writing = bench.editor
        bench.pages.showOther(false)
        bench.select(caret)
        if caret > 0 { scroll(writing, to: caret) }
        let title = writing.titleView.frame.minY - writing.scrollView.contentView.bounds.minY
        let before = height(of: caret, on: writing)
        for _ in 0..<5 {
            bench.pages.showOther(true)
            bench.window.layoutIfNeeded()
            // At the top the title holds still, and the text follows it.
            if caret == 0 {
                #expect(abs(writing.titleView.frame.minY - writing.scrollView.contentView.bounds.minY - title) < 1)
            } else {
                #expect(abs(height(of: caret, on: writing) - before) < 1)
            }
            bench.pages.showOther(false)
            bench.window.layoutIfNeeded()
            #expect(abs(height(of: caret, on: writing) - before) < 1)
        }
    }

    @Test("A window made narrower and wider again in many steps ends with both pages exactly where they were")
    func resizing() throws {
        let bench = try bench(), left = bench.editor, right = try #require(bench.pages.other)
        bench.select(9000)
        scroll(left, to: 9000)
        scroll(right, to: 12_000)
        let before = height(of: 9000, on: left)
        let line = try #require(right.place.top), distance = right.place.topDistance
        for width in Array(stride(from: 1290, through: 940, by: -10)) + Array(stride(from: 940, through: 1300, by: 10)) {
            bench.window.setContentSize(NSSize(width: CGFloat(width), height: 700))
            bench.window.layoutIfNeeded()
            #expect(abs(height(of: 9000, on: left) - before) < 1, "\(width)")
        }
        #expect(right.place.top == line)
        #expect(abs(right.place.topDistance - distance) < 1)
    }

    @Test("Two pages stand side by side with a line between them, and the one with the keyboard can't be closed by its strip")
    func standing() throws {
        let bench = try bench(), left = bench.editor, right = try #require(bench.pages.other)
        let slots = bench.pages.view.subviews.compactMap { $0 as? PageSlot }
        #expect(slots.map(\.frame.width) == [650, 649] && slots.map(\.frame.minX) == [0, 651])
        #expect(slots.map(\.strip.isWritten) == [true, false])
        #expect(slots.map(\.strip.closing.isEnabled) == [false, true])
        #expect(left.page.accessibilityLabel()?.hasSuffix(", left page") == true)
        #expect(right.page.accessibilityLabel()?.hasSuffix(", right page") == true)
        bench.pages.turn(to: right)
        #expect(slots.map(\.strip.isWritten) == [false, true])
        #expect(slots.map(\.strip.closing.isEnabled) == [true, false])
        var closed = 0
        bench.pages.onClose = { closed += 1 }
        slots[0].strip.closing.performClick(nil)
        #expect(closed == 1)
        bench.pages.removeOther()
        bench.window.layoutIfNeeded()
        #expect(bench.editor === right && bench.pages.other == nil && !bench.pages.isOtherShown)
        #expect(bench.pages.view.subviews == [slots[1]] && slots[1].frame == bench.pages.view.bounds)
        #expect(right.page.accessibilityLabel()?.hasSuffix("page") == false)
        bench.check()
    }

    @Test("Where there is room for one, going to the other exchanges them, and both keep their place")
    func exchange() throws {
        let bench = try bench(), left = bench.editor, right = try #require(bench.pages.other)
        scroll(right, to: 5000)
        let before = height(of: 5000, on: right)
        bench.pages.showOther(false)
        #expect(right.view.window == nil && left.view.window != nil)
        bench.type("Still here. ")
        bench.pages.turn(to: right)
        #expect(right.view.window != nil && left.view.window == nil)
        #expect(bench.editor === right && bench.pages.other === left)
        bench.pages.showOther(true)
        bench.window.layoutIfNeeded()
        #expect(abs(height(of: 5000, on: right) - before) < 1)
        let slots = bench.pages.view.subviews.compactMap { $0 as? PageSlot }.sorted { $0.frame.minX < $1.frame.minX }
        #expect(slots.first?.page === left && slots.last?.page === right)
        bench.check()
    }

    @Test("The chapter's name is above the page once its title is out of view")
    func names() throws {
        let bench = try bench(), other = try #require(bench.pages.other)
        let strip = try #require(bench.pages.view.subviews.compactMap { $0 as? PageSlot }.first { $0.page === other }?.strip)
        #expect(strip.name.alphaValue == 0)
        let names = Contents(bench.session.project)
        other.nameOfSection = { names.name(of: $0) }
        bench.type("Any change. ")
        scroll(other, to: 5000)
        #expect(strip.name.alphaValue == 1 && strip.name.stringValue == other.heading && !other.heading.isEmpty)
        #expect(strip.closing.accessibilityLabel() == "Close page, \(other.heading)")
    }

    @Test("The line between the pages goes where it is dragged, never too far, and says where it is")
    func sharing() throws {
        let bench = try bench(), pages = bench.pages
        pages.leastWidth = { 460 }
        var chosen = 0
        pages.onShare = { chosen += 1 }
        func left() -> CGFloat {
            bench.window.layoutIfNeeded()
            return pages.view.subviews.compactMap { $0 as? PageSlot }.map(\.frame.width).first ?? 0
        }
        pages.divider.onDrag(700)
        #expect(left() == 700)
        pages.divider.onDrag(5000)
        #expect(left() == 839)
        pages.divider.onDrag(-20)
        #expect(left() == 460)
        #expect(pages.divider.accessibilityValue() as? Int == 35)
        #expect(pages.divider.accessibilityPerformIncrement())
        #expect(left() > 500)
        pages.divider.onEven()
        #expect(left() == 650 && chosen == 5)
    }

    @Test("A chapter can be dropped on the right half of one page, and on either of two")
    func zones() throws {
        let bench = try bench(), pages = bench.pages
        #expect(pages.zone(at: 100)?.name == "Open here" && pages.zone(at: 100)?.frame.width == 650)
        #expect(pages.zone(at: 1200)?.frame.minX == 651)
        pages.removeOther()
        #expect(pages.zone(at: 100) == nil)
        #expect(pages.zone(at: 1200)?.name == "Open beside" && pages.zone(at: 1200)?.frame.minX == 650)
    }
}
