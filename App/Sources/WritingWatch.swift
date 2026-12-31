import AppKit
import ProjectSession

/// Tells `WritingAttention` when the author turns from the page to the app: the pointer moves, something is clicked, a
/// menu, a panel or a sheet opens, or the window is no longer the one in front.
///
/// What else is about the app says so itself, by calling `turned`: a side that comes or goes, a second page, a row on its
/// way through the sidebar, older versions, and the keyboard when it leaves the page.
final class WritingWatch: NSObject {
    private let attention: WritingAttention
    private var clicks: Any?

    init(_ window: NSWindow, _ attention: WritingAttention) {
        self.attention = attention
        super.init()
        // What is in the window changes, and its frame doesn't. Moves are heard there without asking the window for all of
        // them, which would send each to the page as well.
        (window.contentView?.superview ?? window.contentView)?.addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self
        ))
        // The click goes on to whatever it was meant for.
        clicks = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.attention.turned() }
            return event
        }
        attention.observe(self) { [weak self] event in
            if event == .began { self?.attention.pointerRests(at: NSEvent.mouseLocation) }
        }
        let center = NotificationCenter.default
        for (name, object) in [
            (NSMenu.didBeginTrackingNotification, nil), (NSPopover.willShowNotification, nil),
            (NSWindow.willBeginSheetNotification, window), (NSWindow.didResignKeyNotification, window),
            (NSWindow.willEnterFullScreenNotification, window), (NSWindow.willExitFullScreenNotification, window),
        ] as [(Notification.Name, AnyObject?)] {
            center.addObserver(self, selector: #selector(turned), name: name, object: object)
        }
    }

    isolated deinit { if let clicks { NSEvent.removeMonitor(clicks) } }

    @objc private func turned() { attention.turned() }
    // Coming into the window or leaving it is a movement as well, and may be all that is heard of a quick one.
    @objc func mouseMoved(with event: NSEvent) { attention.pointerMoved(to: NSEvent.mouseLocation) }
    @objc func mouseEntered(with event: NSEvent) { attention.pointerMoved(to: NSEvent.mouseLocation) }
    @objc func mouseExited(with event: NSEvent) { attention.pointerMoved(to: NSEvent.mouseLocation) }
}
