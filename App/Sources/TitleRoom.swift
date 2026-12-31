import AppKit

/// Shows the title in the toolbar only where there is room for it beside all the buttons.
///
/// AppKit keeps a fixed room for a title, however short, and puts buttons away into a menu instead. Here the buttons
/// are what the author needs. The name stays in the Window menu and for VoiceOver.
///
/// The buttons of the page stay over the page while the inspector is open. Where that is too narrow for them, they use
/// the whole width of the window.
final class TitleRoom {
    private weak var window: NSWindow?
    private let sides: [NSSplitViewItem]
    private struct Room: Equatable {
        var toolbar: NSToolbar.Identifier, window: CGFloat, sides: [CGFloat], buttons: Int
        var page: CGFloat { window - sides.reduce(0, +) }
    }
    private var last: Room?
    /// The widest page that was too narrow for the buttons. There is no need to try there again.
    private var tooNarrow: (page: CGFloat, buttons: Int)?

    /// - Parameter sides: the sidebar and the inspector, if the window has them, with the view that holds them.
    init(_ window: NSWindow, sides: [NSSplitViewItem] = [], of split: NSSplitView? = nil) {
        self.window = window
        self.sides = sides
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(windowResized), name: NSWindow.didResizeNotification, object: window)
        if let split { center.addObserver(self, selector: #selector(sidebarMoved), name: NSSplitView.didResizeSubviewsNotification, object: split) }
    }

    @objc private func windowResized() { update() }
    // The split view says so in the middle of its layout, which is no time for another one.
    @objc private func sidebarMoved() { DispatchQueue.main.async { [weak self] in self?.update() } }

    /// Tries the title, and takes it away again before anything is drawn if a button had to go for it.
    func update() {
        guard let window, let toolbar = window.toolbar else { return }
        let buttons = toolbar.items.filter { $0.visibilityPriority == .high && !$0.isHidden }
        // Something else can stand in the place of the page and its sides for a while, with a toolbar of its own.
        let hasSides = toolbar.delegate?.toolbarDefaultItemIdentifiers?(toolbar).contains(.inspectorTrackingSeparator) == true
        let room = Room(
            toolbar: toolbar.identifier, window: window.frame.width,
            sides: hasSides ? sides.map { $0.isCollapsed ? 0 : $0.viewController.view.frame.width } : [], buttons: buttons.count
        )
        if room == last { return }
        last = room
        fit(buttons, room, toolbar, in: window)
        // The edge of the inspector only follows it a moment later, and can still take room away.
        DispatchQueue.main.async { [weak self] in
            guard let self, last == room, !Self.fits(buttons, toolbar, in: window) else { return }
            fit(buttons, room, toolbar, in: window)
        }
    }

    private static func fits(_ buttons: [NSToolbarItem], _ toolbar: NSToolbar, in window: NSWindow) -> Bool {
        window.layoutIfNeeded()
        let seen = toolbar.visibleItems ?? []
        return buttons.allSatisfy { button in seen.contains { $0 === button } }
    }

    private func fit(_ buttons: [NSToolbarItem], _ room: Room, _ toolbar: NSToolbar, in window: NSWindow) {
        func fits() -> Bool { Self.fits(buttons, toolbar, in: window) }
        let hasEdge = room.sides.count > 1
        let isTooNarrow = hasEdge && tooNarrow.map { room.page <= $0.page && room.buttons >= $0.buttons } ?? false
        if hasEdge { keepOverPage(!isTooNarrow, toolbar) }
        window.titleVisibility = .visible
        if fits() { return }
        window.titleVisibility = .hidden
        if isTooNarrow || !hasEdge || fits() { return }
        tooNarrow = (room.page, room.buttons)
        keepOverPage(false, toolbar)
    }

    /// Adds or removes the edge between the buttons of the page and that of the inspector. Even a hidden one holds the
    /// buttons back, so it has to go.
    private func keepOverPage(_ isKept: Bool, _ toolbar: NSToolbar) {
        let edge = toolbar.items.firstIndex { $0.itemIdentifier == .inspectorTrackingSeparator }
        guard isKept == (edge == nil) else { return }
        if let edge {
            // Together with the space after it, which keeps the last button at the end.
            for _ in 0..<2 { toolbar.removeItem(at: edge) }
        } else {
            let end = toolbar.items.count - 1
            for item in [NSToolbarItem.Identifier.flexibleSpace, .inspectorTrackingSeparator] { toolbar.insertItem(withItemIdentifier: item, at: end) }
        }
    }
}
