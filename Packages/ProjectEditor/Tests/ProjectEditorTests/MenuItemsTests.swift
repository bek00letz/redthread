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

    @Test("A button for one thing does it at once, and is a menu only for several")
    func onlyOne() {
        var done: [String] = []
        func item(_ title: String, isChosen: Bool = false) -> NSMenuItem { .doing(title, isChosen: isChosen, symbol: "pencil") { done.append(title) } }
        let button = NSButton(), remark = NSMenuItem(title: "Select words first", action: nil, keyEquivalent: ""), inner = NSMenuItem(title: "This is about", action: nil, keyEquivalent: "")
        inner.submenu = NSMenu()
        inner.submenu?.items = [item("Looks")]
        #expect(NSMenu.only([item("One"), item("Two")]) == nil && NSMenu.only([]) == nil)
        #expect(NSMenu.only([remark]) == nil && NSMenu.only([item("Ticked", isChosen: true)]) == nil)
        for (items, title) in [([item("One")], "One"), ([.sectionHeader(title: "Add"), item("Two"), .separator()], "Two"), ([inner], "Looks")] {
            button.stand(for: items)
            #expect(button.toolTip == title && !button.isHidden && button.accessibilityLabel() == title)
            NSMenu.open(items, below: button)
            #expect(done.last == title)
        }
        #expect(done.count == 3)
        button.stand(for: [item("One"), item("Two")])
        #expect(button.toolTip == "More" && button.accessibilityLabel() == "More")
        button.stand(for: [])
        #expect(button.isHidden)
    }
}
