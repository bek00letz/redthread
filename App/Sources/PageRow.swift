import AppKit
import ProjectEditor

/// The way to something that stands in the page's place, such as the pinboard. It is in the sidebar and looks like a row of the list.
final class PageRow: NSButton {
    var onPress: () -> Void = {}
    /// What it leads to is open.
    private(set) var isChosen = false { didSet { if isChosen != oldValue { dress() } } }
    private let selection = SelectionView(), icon = NSImageView(), words = NSTextField(labelWithString: "")
    private var isPointedAt = false { didSet { if isPointedAt != oldValue { needsDisplay = true } } }

    init(_ name: String, icon symbol: String, identifier: String) {
        super.init(frame: .zero)
        words.stringValue = name
        isBordered = false
        title = ""
        target = self
        action = #selector(press)
        focusRingType = .default
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityLabel(name)
        setAccessibilityIdentifier(identifier)
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        icon.symbolConfiguration = .init(textStyle: .body)
        words.font = .preferredFont(forTextStyle: .body)
        words.lineBreakMode = .byTruncatingTail
        words.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        for part in [selection, icon, words] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            // The button has the name.
            if let part = part as? NSControl { part.isSpoken = false } else { part.setAccessibilityElement(false) }
            addSubview(part)
        }
        // In line with the rows of the list, whose selection keeps the same distance from the sides.
        let side = SidebarRowView.inset - SidebarFooter.inset
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 28),
            selection.leadingAnchor.constraint(equalTo: leadingAnchor, constant: side), selection.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -side),
            selection.topAnchor.constraint(equalTo: topAnchor), selection.bottomAnchor.constraint(equalTo: bottomAnchor),
            icon.centerXAnchor.constraint(equalTo: selection.leadingAnchor, constant: 16), icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            words.leadingAnchor.constraint(equalTo: selection.leadingAnchor, constant: 30), words.centerYAnchor.constraint(equalTo: centerYAnchor),
            words.trailingAnchor.constraint(lessThanOrEqualTo: selection.trailingAnchor, constant: -8),
        ])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
        dress()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// There once there is something to see. While that is open the row doesn't go away under the author's hand.
    func show(if hasSomething: Bool, isOpen: Bool) {
        isChosen = isOpen
        let isAway = !hasSomething && (isHidden || !isOpen)
        guard isHidden != isAway else { return }
        isHidden = isAway
        if !isAway { fadeIn() }
    }

    @objc private func press() { onPress() }

    override func mouseEntered(with event: NSEvent) { isPointedAt = true }
    override func mouseExited(with event: NSEvent) { isPointedAt = false }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        dress()
    }

    /// The whole row takes the click.
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

    private func dress() {
        let place: RowLook.Place = isChosen ? .chosen : .list
        let look = RowLook(.title, place, in: effectiveAppearance)
        selection.place = place
        selection.isHidden = !isChosen
        words.textColor = look.words
        icon.contentTintColor = look.sign
        setAccessibilitySelected(isChosen)
        needsDisplay = true
    }

    private var shape: NSBezierPath { NSBezierPath(roundedRect: selection.frame, xRadius: SidebarRowView.radius, yRadius: SidebarRowView.radius) }

    override func draw(_ dirty: NSRect) {
        guard !isChosen, isPointedAt || isHighlighted else { return }
        NSColor.labelColor.withAlphaComponent(isHighlighted ? 0.1 : 0.05).setFill()
        shape.fill()
    }

    override func drawFocusRingMask() { shape.fill() }
    override var focusRingMaskBounds: NSRect { selection.frame }
}
