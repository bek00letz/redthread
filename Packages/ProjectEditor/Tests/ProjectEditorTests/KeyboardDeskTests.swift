import AppKit
import Testing
@testable import ProjectEditor

/// Nobody types where they can't look: whatever is hidden gives the keyboard to what is seen in its place, before the next key.
@Suite("Where the keyboard goes") @MainActor
struct KeyboardDeskTests {
    private final class Place: NSView, PlaceToType { override var acceptsFirstResponder: Bool { true } }
    private final class List: NSView { override var acceptsFirstResponder: Bool { true } }

    /// A panel with two lists, one of which is seen.
    private final class Panel: NSViewController, KeyboardKeeper {
        var lists = [List(), List()]
        override func loadView() {
            view = NSView()
            lists.forEach(view.addSubview)
            lists[1].isHidden = true
        }
        func turn() { for list in lists { list.isHidden.toggle() } }
        /// The other one comes in its place, and nobody keeps the first.
        func replace() {
            lists.removeFirst().removeFromSuperview()
            lists[0].isHidden = false
        }
        func focus() { view.window?.makeFirstResponder(lists.first { !$0.isHidden }) }
    }

    private let window = NSWindow.forTest(NSSize(width: 400, height: 300))
    private let pages = NSView(), page = Place(), title = Place(), board = List(), panel = Panel(), desk: KeyboardDesk

    init() throws {
        let area = try #require(window.contentView)
        for view in [page, title] { pages.addSubview(view) }
        for view in [pages, board, panel.view] { area.addSubview(view) }
        board.isHidden = true
        desk = KeyboardDesk(window, writingIn: area) { [board, page] in board.isHidden ? page : board }
        window.makeFirstResponder(title)
    }

    private func cover(_ isCovered: Bool) { (pages.isHidden, board.isHidden) = (isCovered, !isCovered) }

    @Test("What covers the page has the next key, also if nobody gave it the keyboard")
    func covered() {
        cover(true)
        desk.neverNobodys()
        #expect(window.firstResponder === board)
        // A list that is done with its click asks for the page once more.
        window.makeFirstResponder(page)
        desk.neverNobodys()
        #expect(window.firstResponder === board)
    }

    @Test("Back from it the author is where they wrote, and not only on the page")
    func back() {
        desk.setAside(pages)
        cover(true)
        window.makeFirstResponder(board)
        cover(false)
        #expect(desk.takeUp(pages))
        #expect(window.firstResponder === title)
        #expect(!desk.takeUp(pages), "Once")
    }

    @Test("Back from it without a word about the keyboard, the board doesn't keep it")
    func backByItself() {
        cover(true)
        window.makeFirstResponder(board)
        cover(false)
        desk.neverNobodys()
        #expect(window.firstResponder === title)
    }

    @Test("In a panel that shows another page now, it goes there and not into the book")
    func panelTurns() {
        window.makeFirstResponder(panel.lists[0])
        panel.turn()
        desk.neverNobodys()
        #expect(window.firstResponder === panel.lists[1])
        window.makeFirstResponder(panel.lists[0])
        desk.neverNobodys()
        #expect(window.firstResponder === panel.lists[1])
    }

    /// Whatever the desk does by itself, without a key.
    private func aMoment() async { await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } } }

    @Test("Also without a key, and when the list is taken out of the window instead of hidden", arguments: [false, true], [false, true])
    func panelTurnsByItself(isTakenOut: Bool, hasKey: Bool) async {
        window.makeFirstResponder(panel.lists[0])
        if isTakenOut { panel.replace() } else { panel.turn() }
        if hasKey { desk.neverNobodys() } else { await aMoment() }
        #expect(window.firstResponder === panel.lists.last)
    }

    @Test("When the whole panel goes, the author writes on where they were", arguments: [false, true])
    func panelGoes(isTakenOut: Bool) async {
        window.makeFirstResponder(panel.lists[0])
        if isTakenOut { panel.view.removeFromSuperview() } else { panel.view.isHidden = true }
        await aMoment()
        #expect(window.firstResponder === title)
    }

    @Test("Whoever only lets go of it is done, and the author writes on where they were")
    func letsGo() async {
        window.makeFirstResponder(panel.lists[0])
        window.makeFirstResponder(nil)
        await aMoment()
        #expect(window.firstResponder === title)
    }

    /// AppKit shows a popover only beside a window on a screen, so the test says itself what AppKit would say.
    @Test("After a popover it goes back to the panel, to what is seen there now", arguments: [false, true])
    func popoverCloses(turns: Bool) {
        window.makeFirstResponder(panel.lists[0])
        let popover = NSPopover.forTest(above: window)
        defer { window.childWindows?.forEach(window.removeChildWindow) }
        // A field in it is done with typing, or its panel turned meanwhile. Nobody has the keyboard.
        if turns { panel.turn() } else { window.makeFirstResponder(nil) }
        NotificationCenter.default.post(name: NSPopover.willCloseNotification, object: popover)
        #expect(window.firstResponder === panel.lists[turns ? 1 : 0])
    }

    @Test("Whoever is seen keeps it")
    func seen() {
        for view in [title, page, panel.lists[0]] as [NSView] {
            window.makeFirstResponder(view)
            desk.neverNobodys()
            #expect(window.firstResponder === view)
        }
    }

    @Test("With nothing in sight the letter goes nowhere, and later the author goes on where they were")
    func nothingInSight() {
        window.contentView?.isHidden = true
        desk.neverNobodys()
        #expect(window.firstResponder === window)
        window.contentView?.isHidden = false
        desk.neverNobodys()
        #expect(window.firstResponder === title)
    }
}
