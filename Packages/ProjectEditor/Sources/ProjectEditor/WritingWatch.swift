import AppKit
import ProjectSession

/// Tells `WritingAttention` when the author turns from the page to the app: something is clicked, Escape or a shortcut is
/// pressed, a menu, a panel or a sheet opens, or the window is no longer the one in front. Each is enough by itself.
///
/// Moving the pointer is not among them, and neither is scrolling, which is reading the page. Decided by the author.
///
/// What else is about the app says so itself, by calling `turned`: a side that comes or goes, a second page, a row on its
/// way through the sidebar, older versions, and the keyboard when it leaves the page.
@MainActor
public final class WritingWatch: NSObject {
    private let attention: WritingAttention
    private weak var window: NSWindow?
    private var hearing: Any?
    /// The press that goes on now, or was the last, met something nobody could see.
    private var isCaught = false
    /// Whether a click would meet something nobody can see now. Then it only brings that back.
    public var isUnseen: (NSEvent) -> Bool = { _ in false }
    /// Told what was heard, for a check that fails. Never any of the text.
    public var note: ((String) -> Void)?

    public init(_ window: NSWindow, _ attention: WritingAttention) {
        self.attention = attention
        self.window = window
        super.init()
        hearing = NSEvent.addLocalMonitorForEvents(matching: [
            .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
            .leftMouseUp, .rightMouseUp, .otherMouseUp,
        ]) { [weak self] event in
            // An event can't be handed from one place to another, so only the answer is.
            let goesOn = MainActor.assumeIsolated { self?.hear(event) ?? true }
            return goesOn ? event : nil
        }
        attention.observe(self) { [weak self] in self?.note?("attention \($0)") }
        let center = NotificationCenter.default
        for (name, object) in [
            (NSMenu.didBeginTrackingNotification, nil), (NSPopover.willShowNotification, nil),
            (NSWindow.willBeginSheetNotification, window), (NSWindow.didResignKeyNotification, window),
            (NSWindow.willEnterFullScreenNotification, window), (NSWindow.willExitFullScreenNotification, window),
        ] as [(Notification.Name, AnyObject?)] {
            center.addObserver(self, selector: #selector(somethingOpened), name: name, object: object)
        }
        center.addObserver(self, selector: #selector(commandGiven), name: NSMenu.willSendActionNotification, object: nil)
    }

    isolated deinit { if let hearing { NSEvent.removeMonitor(hearing) } }

    private func turn(_ why: String) {
        if attention.state != .onApp || attention.isSettled { note?("turned by \(why)") }
        attention.turned()
    }

    /// - Returns: whether the event goes on to whatever it was meant for.
    func hear(_ event: NSEvent) -> Bool {
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            // The second click of two comes before anybody has seen what the first one brought back.
            isCaught = isUnseen(event) || isCaught && event.clickCount > 1
            turn(isCaught ? "a click on something faded" : "a click")
            return !isCaught
        case .keyDown:
            // While a letter is being composed, Escape is about the letter.
            let isComposing = (event.window?.firstResponder as? any NSTextInputClient)?.hasMarkedText() ?? false
            if event.charactersIgnoringModifiers == "\u{1B}", !isComposing { turn("Escape") }
            return true
        default: return !isCaught
        }
    }

    @objc private func somethingOpened(_ notification: Notification) { turn(notification.name.rawValue) }

    /// A shortcut never opens its menu. One that edits the words, such as italic in the middle of a sentence, is a part of
    /// writing.
    @objc private func commandGiven(_ notification: Notification) {
        guard let item = notification.userInfo?["MenuItem"] as? NSMenuItem, let action = item.action else { return }
        if ["undo:", "redo:"].contains(NSStringFromSelector(action)) { return }
        if item.target == nil, let text = window?.firstResponder as? NSTextView, text.responds(to: action) { return }
        turn("a command")
    }
}
