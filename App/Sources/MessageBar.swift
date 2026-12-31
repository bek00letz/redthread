import AppKit
import ProjectEditor

/// A slim bar above the page. It pushes nothing the author is reading under the toolbar, and never takes the focus.
final class MessageBarController: NSSplitViewItemAccessoryViewController {
    var onAct: (Message) -> Void = { _ in }
    var onPutAway: (Message) -> Void = { _ in }
    private var message: Message?
    /// On its way out.
    var isLeaving = false
    /// It can't be seen or pressed, and its room is still there. So the line the author writes in stays where it is.
    private(set) var isEmpty = false

    private let icon = NSImageView(), sign = NSProgressIndicator()
    private let text = NSTextField(wrappingLabelWithString: "")
    private let button = NSButton(title: "", target: nil, action: nil)
    private let close = NSButton()

    override func loadView() {
        icon.contentTintColor = .secondaryLabelColor
        icon.symbolConfiguration = .init(textStyle: .body)
        icon.isSpoken = false
        sign.style = .spinning
        sign.controlSize = .small
        sign.isDisplayedWhenStopped = false
        // The words beside it say so.
        sign.setAccessibilityElement(false)
        text.font = .preferredFont(forTextStyle: .callout)
        text.isSelectable = false
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        text.setContentHuggingPriority(.init(1), for: .horizontal)
        button.target = self
        button.action = #selector(act)
        button.bezelStyle = .push
        close.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Dismiss")
        close.imagePosition = .imageOnly
        close.isBordered = false
        close.contentTintColor = .secondaryLabelColor
        close.toolTip = "Dismiss"
        close.target = self
        close.action = #selector(putAway)
        for view in [icon, sign, button, close] as [NSView] { view.setContentHuggingPriority(.required, for: .horizontal) }
        let row = BarRow([icon, sign, text, button, close], roomy: [(text, 150)], folding: [button], spacing: 10)
        row.edgeInsets = NSEdgeInsets(top: 8, left: 16, bottom: 8, right: 12)
        close.widthAnchor.constraint(greaterThanOrEqualToConstant: 24).isActive = true
        close.heightAnchor.constraint(greaterThanOrEqualToConstant: 24).isActive = true
        view = row
        fill()
    }

    func show(_ message: Message) {
        setEmpty(false)
        guard message != self.message else { return }
        self.message = message
        if isViewLoaded { fill() }
        // Said once to someone who can't see the bar appear.
        NSAccessibility.post(element: NSApp.mainWindow ?? NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: message.text,
            .priority: (message.isProblem ? NSAccessibilityPriorityLevel.high : .medium).rawValue,
        ])
    }

    func setEmpty(_ isEmpty: Bool) {
        guard isEmpty != self.isEmpty else { return }
        self.isEmpty = isEmpty
        (view as? BarRow)?.isEmpty = isEmpty
        Motion.fade(view, to: isEmpty ? 0 : 1)
    }

    private func fill() {
        guard let message else { return }
        icon.image = NSImage(systemSymbolName: message.symbol, accessibilityDescription: nil)
        icon.isHidden = message.isUnderWay
        sign.isHidden = !message.isUnderWay
        if message.isUnderWay { sign.startAnimation(nil) } else { sign.stopAnimation(nil) }
        icon.contentTintColor = message.isProblem ? .systemRed : .secondaryLabelColor
        text.stringValue = message.text
        button.isHidden = message.action == nil
        button.title = message.action?.title ?? ""
        close.isHidden = !message.isDismissable
    }

    @objc private func act() { if let message { onAct(message) } }
    @objc private func putAway() { if let message { onPutAway(message) } }
}

/// Clicks go through it while it is empty.
private final class BarRow: FoldingRow {
    var isEmpty = false
    override func hitTest(_ point: NSPoint) -> NSView? { isEmpty ? nil : super.hitTest(point) }
    override func accessibilityChildren() -> [Any]? { isEmpty ? [] : super.accessibilityChildren() }
}
