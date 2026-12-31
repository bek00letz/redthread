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
        let lists = [List(), List()]
        override func loadView() {
            view = NSView()
            lists.forEach(view.addSubview)
            lists[1].isHidden = true
        }
        func turn() { for list in lists { list.isHidden.toggle() } }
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
