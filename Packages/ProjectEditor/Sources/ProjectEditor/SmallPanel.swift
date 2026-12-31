import AppKit

/// Something in a small panel that has to tidy up once the panel can't be seen any more.
@MainActor
public protocol SmallPanelContent: NSViewController {
    func panelIsGone()
}

/// A small panel that a button, a command or a number on the page opens. All of them open and close here.
///
/// A popover fades out for a moment. AppKit still calls it shown then, and showing it again does nothing. So every opening
/// has a popover of its own, and one that is on its way out is closed for everybody. Whatever AppKit still says about it
/// has nothing to do with the next one.
///
/// It hangs from an anchor of its own and not from the button itself. AppKit eats a click on the view a popover hangs from,
/// and a button that didn't hear the first click ignores a second one soon after. On the page that would be every click.
@MainActor
public final class SmallPanel: NSObject, NSPopoverDelegate {
    public enum Place {
        case beside(NSRect, of: NSView, NSRectEdge)
        case below(NSToolbarItem)
    }

    private let clicks: Clicks
    private(set) var popover: NSPopover?
    private var closedIn: TimeInterval?
    private var isClosingItself = false

    /// It begins to close, for whatever reason. What it showed stays in it until it has faded.
    public var onClose: () -> Void = {}

    public override convenience init() { self.init(.shared) }

    init(_ clicks: Clicks) {
        self.clicks = clicks
        super.init()
    }

    /// Not while it fades out.
    public var isOpen: Bool { popover?.isShown == true }

    /// The click on its button that is just being handled has closed it already: a click outside a popover closes it, and its
    /// button is outside. Asked again, that click would open it once more. A click that comes later always counts.
    public var wasClosedByThisClick: Bool {
        guard let closedIn, closedIn == clicks.current else { return false }
        self.closedIn = nil
        return true
    }

    /// - Returns: whether it is there. Without a place that can be seen it isn't.
    @discardableResult
    public func open(_ content: NSViewController, size: NSSize? = nil, _ place: Place) -> Bool {
        close()
        let new = AnchoredPopover()
        new.contentViewController = content
        if let size { new.contentSize = size }
        // A click anywhere else puts it away.
        new.behavior = .transient
        new.delegate = self
        popover = new
        closedIn = nil
        switch place {
        case .below(let item): new.show(relativeTo: item)
        case .beside(let rect, let view, let edge):
            guard view.window != nil else { break }
            let anchor = PanelAnchor(frame: rect)
            anchor.isTurned = view.isFlipped
            // The button can change its width while the panel is open.
            if rect == view.bounds { anchor.autoresizingMask = [.width, .height] }
            view.addSubview(anchor)
            new.anchor = anchor
            new.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: edge)
        }
        if !isOpen { new.anchor?.removeFromSuperview() }
        // At once. While it fades in, a letter would still go to whatever is behind it.
        if isOpen { (content as? any KeyboardKeeper)?.focus() }
        return isOpen
    }

    public func close() {
        isClosingItself = true
        popover?.close()
        isClosingItself = false
    }

    /// Changes what is in it or how large it is.
    public func change(isAnimated: Bool, _ body: () -> Void) {
        popover?.animates = isAnimated
        body()
        popover?.animates = true
    }

    public var size: NSSize {
        get { popover?.contentSize ?? .zero }
        set { if let popover, popover.contentSize != newValue { popover.contentSize = newValue } }
    }

    /// AppKit can have chosen another view in the meantime. Whoever is typing in there already isn't disturbed.
    public func popoverDidShow(_ notification: Notification) {
        guard let popover, notification.object as? NSPopover === popover, let keeper = popover.contentViewController as? any KeyboardKeeper,
              (keeper.view.window?.firstResponder as? NSView)?.isDescendant(of: keeper.view) != true else { return }
        keeper.focus()
    }

    public func popoverWillClose(_ notification: Notification) {
        guard let popover, notification.object as? NSPopover === popover else { return }
        self.popover = nil
        closedIn = isClosingItself ? nil : clicks.current
        onClose()
    }

    public func popoverDidClose(_ notification: Notification) {
        guard let old = notification.object as? NSPopover else { return }
        (old.contentViewController as? any SmallPanelContent)?.panelIsGone()
        // What is in it often holds it. Neither would ever go away, and VoiceOver would still find what it showed.
        old.contentViewController = nil
        (old as? AnchoredPopover)?.anchor?.removeFromSuperview()
    }
}

private final class AnchoredPopover: NSPopover {
    var anchor: PanelAnchor?
}

/// Where a panel hangs. Nobody sees it, and the pointer goes through it.
private final class PanelAnchor: NSView {
    var isTurned = false
    override var isFlipped: Bool { isTurned }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Which click is going on. A click begins when the mouse goes down, and is over once everybody has heard that it went up.
@MainActor
final class Clicks {
    static let shared = Clicks(isListening: true)
    private var began: TimeInterval?

    init(isListening: Bool = false) {
        guard isListening else { return }
        // For as long as the app runs.
        _ = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
            let time = event.timestamp, isDown = event.type == .leftMouseDown
            MainActor.assumeIsolated {
                if isDown { self?.mouseWentDown(at: time) } else { DispatchQueue.main.async { [began = self?.began] in self?.ended(began) } }
            }
            return event
        }
    }

    /// When the click began that is being handled now. Nil for a key, and for VoiceOver.
    var current: TimeInterval? {
        guard let event = NSApplication.shared.currentEvent else { return began }
        // A popover hears of the mouse before anybody else does.
        if event.type == .leftMouseDown { return event.timestamp }
        return [.leftMouseUp, .leftMouseDragged].contains(event.type) ? began : nil
    }

    func mouseWentDown(at time: TimeInterval) { began = time }
    /// Another one may have begun in the meantime.
    func ended(_ click: TimeInterval?) { if began == click { began = nil } }
}
