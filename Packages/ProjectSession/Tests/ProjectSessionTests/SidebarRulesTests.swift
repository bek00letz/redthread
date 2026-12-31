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

    // MARK: Both sides of the window

    private func both(sidebar: Double = 240, inspector: Double = 270) -> WindowFit {
        WindowFit(sidebar: SidebarFit(width: sidebar), inspector: SidebarFit(width: inspector))
    }

    @Test("The panel on the right is closed at first, and then nothing else changes")
    func closedAtFirst() {
        var fit = WindowFit(), alone = SidebarFit()
        for window in stride(from: 380.0, to: 1600, by: 7) {
            #expect(fit.fitted(in: window, page: 460) == alone.fitted(in: window, page: 460).map { [.sidebar: $0] } ?? [:])
        }
    }

    @Test("The page always keeps its room, whatever the window's size")
    func pageFirst() {
        for last in WindowFit.Side.allCases {
            var fit = both()
            fit.show(last, in: 1600, page: 460)
            for window in stride(from: 1600.0, to: 380, by: -3) {
                let widths = fit.fitted(in: window, page: 460)
                if !widths.isEmpty { #expect(window - widths.values.reduce(0, +) >= 460) }
                #expect(widths.values.allSatisfy { $0 >= SidebarFit.least })
                #expect(widths.count == (window >= 460 + 380 ? 2 : window >= 460 + 190 ? 1 : 0), "\(window)")
                if widths.count == 1 { #expect(widths[last] != nil, "The one asked for last stays") }
            }
            // With room again, both are as wide as the author made them.
            #expect(fit.fitted(in: 1600, page: 460) == [.sidebar: 240, .inspector: 270])
        }
    }

    @Test("Where there is room for one, asking for the other exchanges them, and neither is closed for good")
    func exchange() {
        var fit = both()
        #expect(fit.fitted(in: 700, page: 460) == [.inspector: 240])
        fit.show(.sidebar, in: 700, page: 460)
        #expect(fit.fitted(in: 700, page: 460) == [.sidebar: 240])
        fit.show(.inspector, in: 700, page: 460)
        #expect(fit.fitted(in: 700, page: 460) == [.inspector: 240])
        // Closed by hand, it leaves its room to the sidebar.
        fit.hide(.inspector, in: 700, page: 460)
        #expect(fit.fitted(in: 700, page: 460) == [.sidebar: 240])
        #expect(fit.fitted(in: 1600, page: 460) == [.sidebar: 240])
    }

    @Test("In the smallest window one of them can be had anyway, never both")
    func smallest() {
        var fit = both()
        #expect(fit.fitted(in: 380, page: 460) == [:])
        fit.show(.sidebar, in: 380, page: 460)
        #expect(fit.fitted(in: 380, page: 460) == [.sidebar: 190])
        fit.show(.inspector, in: 380, page: 460)
        #expect(fit.fitted(in: 380, page: 460) == [.inspector: 190])
        fit.hide(.inspector, in: 380, page: 460)
        #expect(fit.fitted(in: 380, page: 460) == [:])
        #expect(fit.fitted(in: 1600, page: 460).count == 2, "Sending it away there was not a wish for wide windows")
    }

    @Test("A search that needed the sidebar's place leaves everything as it was", arguments: [380.0, 700, 1600])
    func lent(window: Double) {
        for isSidebarHidden in [false, true] {
            var fit = WindowFit(sidebar: SidebarFit(isHidden: isSidebarHidden), inspector: SidebarFit(width: 270))
            fit.show(.inspector, in: window, page: 460)
            let before = fit.fitted(in: window, page: 460), wide = fit.fitted(in: 1600, page: 460)
            fit.show(.inspector, in: window, page: 460)
            #expect(before[.inspector] != nil)
            guard before[.sidebar] == nil else { continue }
            fit.lend(.sidebar, in: window, page: 460)
            #expect(fit.fitted(in: window, page: 460)[.sidebar] != nil)
            #expect(fit.isHidden(.sidebar) == isSidebarHidden, "It was no choice, so it isn't remembered as one")
            fit.giveBack(.sidebar)
            #expect(fit.fitted(in: window, page: 460) == before)
            #expect(fit.fitted(in: 1600, page: 460) == wide)
        }
    }

    @Test("What the author asks for during a search stays")
    func askedForMeanwhile() {
        var fit = WindowFit(sidebar: SidebarFit(isHidden: true))
        fit.lend(.sidebar, in: 700, page: 460)
        fit.show(.inspector, in: 700, page: 460)
        fit.giveBack(.sidebar)
        #expect(fit.fitted(in: 700, page: 460) == [.inspector: 240])
        #expect(fit.fitted(in: 1600, page: 460) == [.inspector: 270], "The sidebar is hidden as before")
        fit.lend(.sidebar, in: 1600, page: 460)
        fit.keep(.sidebar)
        fit.giveBack(.sidebar)
        #expect(fit.fitted(in: 1600, page: 460).count == 2, "The rows were needed, so they stay")
    }

    @Test("Nothing that happens for want of room is kept as the author's choice", arguments: [380.0, 500, 649, 700, 839])
    func onlyAChoiceIsKept(window: Double) {
        var fit = WindowFit()
        func stays(_ what: Comment) {
            #expect(!fit.isHidden(.sidebar), what)
            // Another window begins with what is kept.
            var next = WindowFit(sidebar: SidebarFit(width: fit.sidebar.width, isHidden: fit.isHidden(.sidebar)))
            #expect(next.fitted(in: 1080, page: 460) == [.sidebar: 240], what)
        }
        _ = fit.fitted(in: window, page: 460)
        stays("too narrow")
        fit.show(.inspector, in: window, page: 460)
        _ = fit.fitted(in: window, page: 460)
        stays("the panel took its place")
        fit.lend(.sidebar, in: window, page: 460)
        _ = fit.fitted(in: window, page: 460)
        stays("lent to a search")
        fit.giveBack(.sidebar)
        stays("given back")
        fit.hide(.inspector, in: window, page: 460)
        stays("the panel is gone")
        guard window < 460 + SidebarFit.least else { return }
        fit.show(.sidebar, in: window, page: 460)
        fit.hide(.sidebar, in: window, page: 460)
        stays("asked for where there is no room, and sent away again")
    }

    @Test("Opened for a moment in a narrow window, the panel is closed in a wide one as before")
    func onlyForAMoment() {
        var fit = WindowFit()
        fit.show(.inspector, in: 380, page: 460)
        #expect(fit.fitted(in: 380, page: 460) == [.inspector: 190])
        fit.hide(.inspector, in: 380, page: 460)
        #expect(fit.inspector.isHidden)
        #expect(fit.fitted(in: 1600, page: 460) == [.sidebar: 240])
    }
}
