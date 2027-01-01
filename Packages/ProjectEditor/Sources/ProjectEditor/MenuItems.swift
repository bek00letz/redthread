import AppKit

@MainActor
extension NSMenuItem {
    /// An item that knows by itself what to do.
    public static func doing(_ title: String, isChosen: Bool = false, _ act: @escaping @MainActor () -> Void) -> NSMenuItem {
        let act = Act(act), item = NSMenuItem(title: title, action: #selector(Act.run), keyEquivalent: "")
        item.target = act
        // A menu item doesn't keep its target.
        item.representedObject = act
        item.state = isChosen ? .on : .off
        return item
    }

    @MainActor private final class Act: NSObject {
        private let act: @MainActor () -> Void
        init(_ act: @escaping @MainActor () -> Void) { self.act = act }
        @objc func run() { act() }
    }
}

@MainActor
extension NSMenu {
    /// Nil when there is nothing in it to choose, asked right before it would open. AppKit shows such a menu all the same, as a
    /// small white dot. So a list says in `menu(for:)` whether there is one.
    public var unlessEmpty: NSMenu? {
        delegate?.menuNeedsUpdate?(self)
        return items.contains { !$0.isHidden && !$0.isSeparatorItem } ? self : nil
    }

    /// Opens a menu with these below what was clicked, and with nothing to choose none.
    public static func open(_ items: [NSMenuItem], below view: NSView) {
        let menu = NSMenu()
        menu.items = items
        menu.unlessEmpty?.popUp(positioning: nil, at: NSPoint(x: 0, y: view.isFlipped ? view.bounds.maxY + 4 : -4), in: view)
    }
}
