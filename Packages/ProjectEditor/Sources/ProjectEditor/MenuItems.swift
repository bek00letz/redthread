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
