import AppKit
import ProjectModel
import ProjectSession

/// The library's window. There is one, and it goes away once a project is open.
final class LibraryWindowController: NSWindowController {
    private let list: LibraryListController

    init(_ library: ProjectLibrary) {
        list = LibraryListController(library)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true
        )
        super.init(window: window)
        window.title = "Library"
        window.contentViewController = list
        window.minSize = NSSize(width: 320, height: 300)
        window.toolbarStyle = .unified
        window.tabbingMode = .disallowed
        window.isRestorable = false
        window.isReleasedWhenClosed = false
        window.delegate = self
        let toolbar = NSToolbar(identifier: "Library")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
        window.setContentSize(NSSize(width: 560, height: 640))
        window.center()
        #if DEBUG
        if let size = Rehearsal.windowSize {
            window.setContentSize(size)
            return
        }
        #endif
        window.setFrameAutosaveName("Library")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// - Parameter id: a project to point out, such as one that could not be opened.
    func show(pointingAt id: LibraryProject.ID? = nil) {
        list.refresh()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        list.focus()
        if let id { list.mark(id) }
    }

    func applyTextSize() { list.applyTextSize() }

    #if DEBUG
    func show(invented projects: [LibraryProject]) {
        list.invented = projects
        show()
    }
    #endif
}

extension LibraryWindowController: NSWindowDelegate {
    // Files may have been moved, or a drive connected, while the author was elsewhere.
    func windowDidBecomeKey(_ notification: Notification) { list.refresh() }
}

extension LibraryWindowController: NSToolbarDelegate {
    private static let add = NSToolbarItem.Identifier("AddProject")

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.flexibleSpace, Self.add] }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(toolbar) }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar isInserted: Bool
    ) -> NSToolbarItem? {
        guard identifier == Self.add else { return nil }
        let item = NSMenuToolbarItem(itemIdentifier: identifier)
        item.label = "Add"
        item.toolTip = "Start or add a project"
        item.image = NSImage(systemSymbolName: "plus", accessibilityDescription: "Start or add a project")
        let menu = NSMenu()
        menu.addItem(withTitle: "New project", action: #selector(AppDelegate.newProject(_:)), keyEquivalent: "")
        let add = NSMenuItem(title: "Add a project…", action: #selector(LibraryListController.addProject(_:)), keyEquivalent: "")
        add.subtitle = "Its file stays where it is"
        add.target = list
        menu.addItem(add)
        item.menu = menu
        item.showsIndicator = false
        return item
    }
}
