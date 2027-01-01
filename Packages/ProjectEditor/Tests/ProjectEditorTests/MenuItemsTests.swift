import AppKit
import Testing
@testable import ProjectEditor

@Suite("Menus") @MainActor
struct MenuItemsTests {
    /// A list as the sidebar, the library and the lists beside the page are.
    private final class List: NSTableView, NSTableViewDataSource, NSMenuDelegate {
        override func menu(for event: NSEvent) -> NSMenu? { super.menu(for: event)?.unlessEmpty }
        func numberOfRows(in tableView: NSTableView) -> Int { 2 }
        func menuNeedsUpdate(_ menu: NSMenu) { menu.items = clickedRow == 1 ? [.doing("Rename") {}] : [] }
    }

    @Test("A list has a menu where there is something to choose, and below its rows or on a heading none")
    func lists() throws {
        let window = NSWindow.forTest(NSSize(width: 300, height: 400)), list = List(frame: NSRect(x: 0, y: 0, width: 300, height: 400)), menu = NSMenu()
        window.contentView = list
        list.addTableColumn(NSTableColumn(identifier: .init("only")))
        (list.dataSource, menu.delegate, list.menu) = (list, list, menu)
        list.reloadData()
        func titles(_ y: CGFloat) throws -> [String]? {
            let event = try #require(NSEvent.mouseEvent(
                with: .rightMouseDown, location: list.convert(NSPoint(x: 40, y: y), to: nil), modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            ))
            return list.menu(for: event)?.items.map(\.title)
        }
        #expect(try titles(list.rect(ofRow: 1).midY) == ["Rename"])
        #expect(try titles(list.rect(ofRow: 0).midY) == nil, "A heading")
        #expect(try titles(390) == nil, "Below the last row")
        #expect(try titles(list.rect(ofRow: 1).midY) == ["Rename"])
    }

    @Test("Lines and hidden items alone are nothing to choose")
    func nothing() {
        let menu = NSMenu(), hidden = NSMenuItem.doing("Rename") {}
        #expect(menu.unlessEmpty == nil)
        hidden.isHidden = true
        menu.items = [.separator(), hidden]
        #expect(menu.unlessEmpty == nil)
        hidden.isHidden = false
        #expect(menu.unlessEmpty === menu)
    }
}
