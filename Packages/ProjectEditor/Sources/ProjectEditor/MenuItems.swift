import AppKit

@MainActor
extension NSMenuItem {
    /// An item that knows by itself what to do.
    /// - Parameter symbol: the sign of a button that does only this.
    public static func doing(_ title: String, isChosen: Bool = false, symbol: String? = nil, _ act: @escaping @MainActor () -> Void) -> NSMenuItem {
        let act = Act(act, symbol), item = NSMenuItem(title: title, action: #selector(Act.run), keyEquivalent: "")
        item.target = act
        // A menu item doesn't keep its target.
        item.representedObject = act
        item.state = isChosen ? .on : .off
        return item
    }

    fileprivate var symbol: String? { (representedObject as? Act)?.symbol }

    @MainActor private final class Act: NSObject {
        private let act: @MainActor () -> Void
        let symbol: String?
        init(_ act: @escaping @MainActor () -> Void, _ symbol: String?) { (self.act, self.symbol) = (act, symbol) }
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

    /// The only thing there is to do among these. A menu with one entry makes two clicks out of one, so a button does it at once.
    public static func only(_ items: [NSMenuItem]) -> NSMenuItem? {
        let all = items.filter { !$0.isHidden && !$0.isSeparatorItem && !$0.isSectionHeader }
        guard all.count == 1, let one = all.first else { return nil }
        if let inner = one.submenu { return only(inner.items) }
        // One that is ticked says something, and one that does nothing explains why.
        return one.action != nil && one.isEnabled && one.state == .off ? one : nil
    }

    /// What a button does with these: a menu below it, the thing itself if there is only one, and nothing if there is none. It is
    /// the one place where a button opens a menu, and Tools/PackageChecks/one_place.py sees to that.
    /// - Parameter isAbove: for a button at the foot of a window.
    public static func open(_ items: [NSMenuItem], below view: NSView, isAbove: Bool = false) {
        let menu = NSMenu()
        menu.items = items
        let y = isAbove ? (view.isFlipped ? 0 : view.bounds.height) : view.isFlipped ? view.bounds.maxY + 4 : -4
        open(menu, at: NSPoint(x: 0, y: y), in: view, isAbove: isAbove)
    }

    /// The same for what a board draws, which is clicked like a button and is no view of its own.
    public static func open(_ menu: NSMenu, at place: NSPoint, in view: NSView, isAbove: Bool = false) {
        if let only = only(menu.items), let action = only.action {
            NSApp.sendAction(action, to: only.target, from: only)
            return
        }
        menu.unlessEmpty?.popUp(positioning: isAbove ? menu.items.last : nil, at: place, in: view)
    }
}

extension NSButton {
    /// Makes it the button for these, as `NSMenu.open` treats them: "…" for several, the sign and the words of the only one, and out
    /// of the way if there is none.
    public func stand(for items: [NSMenuItem]) {
        let only = NSMenu.only(items), title = only?.title ?? "More"
        isHidden = items.isEmpty
        image = NSImage(systemSymbolName: only?.symbol ?? "ellipsis.circle", accessibilityDescription: title)
        toolTip = title
        setAccessibilityLabel(title)
    }
}
