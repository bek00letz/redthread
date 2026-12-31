import AppKit

/// A slim bar above the page. It pushes nothing the author is reading under the toolbar, and never takes the focus.
final class MessageBarController: NSSplitViewItemAccessoryViewController {
    var onAct: (Message) -> Void = { _ in }
    var onPutAway: (Message) -> Void = { _ in }
    private var message: Message?
    /// On its way out.
    var isLeaving = false

    private let icon = NSImageView()
    private let text = NSTextField(wrappingLabelWithString: "")
    private let button = NSButton(title: "", target: nil, action: nil)
    private let close = NSButton()

    override func loadView() {
        icon.contentTintColor = .secondaryLabelColor
        icon.symbolConfiguration = .init(textStyle: .body)
        icon.setAccessibilityElement(false)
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
        for view in [icon, button, close] as [NSView] {
            view.setContentHuggingPriority(.required, for: .horizontal)
            view.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        // The bar never makes the window wider. The page can be as narrow as the sidebar.
        button.setContentCompressionResistancePriority(.init(NSLayoutConstraint.Priority.windowSizeStayPut.rawValue - 1), for: .horizontal)
        let row = MessageRow(icon, text, button, close)
        row.edgeInsets = NSEdgeInsets(top: 8, left: 16, bottom: 8, right: 12)
        close.widthAnchor.constraint(greaterThanOrEqualToConstant: 24).isActive = true
        close.heightAnchor.constraint(greaterThanOrEqualToConstant: 24).isActive = true
        view = row
        fill()
    }

    func show(_ message: Message) {
        guard message != self.message else { return }
        self.message = message
        if isViewLoaded { fill() }
        // Said once to someone who can't see the bar appear.
        NSAccessibility.post(element: NSApp.mainWindow ?? NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: message.text,
            .priority: (message.isProblem ? NSAccessibilityPriorityLevel.high : .medium).rawValue,
        ])
    }

    private func fill() {
        guard let message else { return }
        icon.image = NSImage(systemSymbolName: message.symbol, accessibilityDescription: nil)
        icon.contentTintColor = message.isProblem ? .systemRed : .secondaryLabelColor
        text.stringValue = message.text
        button.isHidden = message.action == nil
        button.title = message.action?.title ?? ""
        close.isHidden = !message.isDismissable
    }

    @objc private func act() { if let message { onAct(message) } }
    @objc private func putAway() { if let message { onPutAway(message) } }
}

/// One line. Where that is too narrow for the words and the button, the button goes below the words.
private final class MessageRow: NSStackView {
    private let line: NSStackView
    private let button: NSButton
    private static let leastWords: CGFloat = 150

    init(_ icon: NSView, _ text: NSView, _ button: NSButton, _ close: NSView) {
        line = NSStackView(views: [icon, text, button, close])
        line.spacing = 10
        line.alignment = .centerY
        self.button = button
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 6
        addArrangedSubview(line)
        // Below the words, the line still goes from one edge to the other.
        line.trailingAnchor.constraint(equalTo: layoutMarginsGuide.trailingAnchor).isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        // The icon, the close button and the space between them.
        let others = 24 + 20 + line.spacing * 3 + edgeInsets.left + edgeInsets.right
        let isBelow = button.superview === self
        let isNarrow = !button.isHidden && bounds.width < button.intrinsicContentSize.width + Self.leastWords + others
        guard isNarrow != isBelow, bounds.width > 0 else { return }
        button.removeFromSuperview()
        if isNarrow { addArrangedSubview(button) } else { line.insertArrangedSubview(button, at: 2) }
        super.layout()
    }
}
