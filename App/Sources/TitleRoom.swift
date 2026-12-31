import AppKit

/// Shows the title in the toolbar only where there is room for it beside all the buttons.
///
/// AppKit keeps a fixed room for a title, however short, and puts buttons away into a menu instead. Here the buttons
/// are what the author needs. The name stays in the Window menu and for VoiceOver.
final class TitleRoom {
    private weak var window: NSWindow?
    private let sidebar: NSSplitViewItem?
    private struct Room: Equatable {
        var window: CGFloat, sidebar: CGFloat, buttons: Int
    }
    private var last: Room?

    /// - Parameter sidebar: if the window has one, with the view that holds it.
    init(_ window: NSWindow, sidebar: NSSplitViewItem? = nil, of split: NSSplitView? = nil) {
        self.window = window
        self.sidebar = sidebar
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
        let beside = sidebar.map { $0.isCollapsed ? 0 : $0.viewController.view.frame.width } ?? 0
        let room = Room(window: window.frame.width, sidebar: beside, buttons: buttons.count)
        if room == last { return }
        last = room
        window.titleVisibility = .visible
        window.layoutIfNeeded()
        let seen = toolbar.visibleItems ?? []
        if !buttons.allSatisfy({ button in seen.contains { $0 === button } }) { window.titleVisibility = .hidden }
    }
}
