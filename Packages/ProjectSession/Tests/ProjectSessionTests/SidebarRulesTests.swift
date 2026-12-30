import Foundation
import InventedText
import ProjectModel
import Testing
@testable import ProjectSession

@Suite("What the sidebar shows")
struct SidebarRulesTests {
    /// Every row that holds something, however deep.
    private func holders(_ items: [ContentsItem]) -> [ContentsItem] {
        items.filter { !$0.children.isEmpty }.flatMap { [$0] + holders($0.children) }
    }

    private func holdsScenes(_ item: ContentsItem) -> Bool {
        if case .scene = item.children.first?.id { true } else { false }
    }

    @Test("In a long book only the section being worked on shows its scenes")
    func onlyTheOneBeingWorkedOn() throws {
        let contents = Contents(try InventedText.long(chapters: 6, wordsPerChapter: 300, scenesPerChapter: 4))
        let folding = Folding(), chapters = holders(contents.zones).filter(holdsScenes)
        #expect(chapters.count == 6)
        for chapter in chapters {
            let open = chapters.filter { folding.isOpen($0, workingIn: chapter.id.section) }
            #expect(open.map(\.id) == [chapter.id])
        }
        #expect(!chapters.contains { folding.isOpen($0, workingIn: nil) })
    }

    @Test("Parts always list their chapters")
    func parts() throws {
        let contents = Contents(try InventedText.novel()), folding = Folding()
        let others = holders(contents.zones).filter { !holdsScenes($0) }
        #expect(others.count > 1)
        #expect(others.allSatisfy { folding.isOpen($0, workingIn: nil) })
    }

    @Test("What the author opened or closed by hand wins, also after another launch")
    func byHand() throws {
        let contents = Contents(try InventedText.long(chapters: 3, wordsPerChapter: 300, scenesPerChapter: 4))
        let chapters = holders(contents.zones).filter(holdsScenes)
        var memory = WindowMemory()
        memory.folding.choose(chapters[0].id, isOpen: false)
        memory.folding.choose(chapters[1].id, isOpen: true)
        let again = try JSONDecoder().decode(WindowMemory.self, from: JSONEncoder().encode(memory)).folding
        for section in chapters.map(\.id.section) + [nil] {
            #expect(!again.isOpen(chapters[0], workingIn: section))
            #expect(again.isOpen(chapters[1], workingIn: section))
        }
        var changed = again
        changed.choose(chapters[0].id, isOpen: true)
        #expect(changed.isOpen(chapters[0], workingIn: nil))
    }

    @Test("The sidebar goes away when the page gets tight, and comes back with the width it had")
    func room() {
        var fit = SidebarFit(width: 300)
        for page in [300.0, 460, 850] {
            #expect(fit.fitted(in: page + 500, page: page) == 300)
            #expect(fit.fitted(in: page + 250, page: page) == 250)
            #expect(fit.fitted(in: page + 190, page: page) == 190)
            #expect(fit.fitted(in: page + 189, page: page) == nil)
            #expect(fit.fitted(in: page + 500, page: page) == 300)
        }
    }

    @Test("In a narrow window the author can still have it, until there is room again")
    func shownAnyway() {
        var fit = SidebarFit()
        #expect(fit.fitted(in: 500, page: 460) == nil)
        fit.show(in: 500, page: 460)
        #expect(fit.fitted(in: 500, page: 460) == 190)
        #expect(fit.fitted(in: 480, page: 460) == 190)
        #expect(fit.fitted(in: 900, page: 460) == 240)
        #expect(fit.fitted(in: 500, page: 460) == nil)
        fit.show(in: 500, page: 460)
        fit.hide(in: 500, page: 460)
        #expect(fit.fitted(in: 500, page: 460) == nil)
        // Sending it away there was not a wish for wide windows.
        #expect(fit.fitted(in: 900, page: 460) == 240)
    }

    @Test("If the author hid it, more room does not bring it back")
    func hidden() {
        var fit = SidebarFit()
        fit.hide(in: 900, page: 460)
        #expect(fit.isHidden)
        #expect(fit.fitted(in: 900, page: 460) == nil)
        #expect(fit.fitted(in: 500, page: 460) == nil)
        #expect(fit.fitted(in: 1400, page: 460) == nil)
        fit.show(in: 900, page: 460)
        #expect(fit.fitted(in: 900, page: 460) == 240)
    }
}
