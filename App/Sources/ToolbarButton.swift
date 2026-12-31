import AppKit

/// Every button in a toolbar of the app is made here, so that none is without a name. What a button shows is not enough:
/// VoiceOver and the menu of a narrow toolbar only know its `label`.
enum ToolbarButton {
    enum Look {
        /// The name itself is on the button.
        case words
        /// - Parameter spoken: what the symbol says, if that is more than the name.
        case symbol(String, spoken: String? = nil)
    }

    /// - Parameter isMain: what the author most likely wants next. A toolbar has one at most.
    static func make(
        _ identifier: NSToolbarItem.Identifier, _ name: String, _ look: Look = .words, tip: String, isMain: Bool = false,
        target: AnyObject? = nil, _ action: Selector?
    ) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: identifier)
        dress(item, name, look, tip)
        item.target = target
        item.action = action
        item.isBordered = true
        if isMain { item.style = .prominent }
        return item
    }

    /// One that opens a menu.
    static func make(_ identifier: NSToolbarItem.Identifier, _ name: String, _ look: Look, tip: String, menu: NSMenu) -> NSToolbarItem {
        let item = NSMenuToolbarItem(itemIdentifier: identifier)
        dress(item, name, look, tip)
        item.menu = menu
        item.showsIndicator = false
        return item
    }

    private static func dress(_ item: NSToolbarItem, _ name: String, _ look: Look, _ tip: String) {
        item.label = name
        item.toolTip = tip
        switch look {
        case .words: item.title = name
        case .symbol(let symbol, let spoken): item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: spoken ?? name)
        }
        // In a narrow window the title gives way, not the buttons.
        item.visibilityPriority = .high
    }
}
