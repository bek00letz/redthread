import AppKit

/// Words to press, without a frame until the pointer is on them.
public final class QuietButton: NSButton {
    public static let height: CGFloat = 32, edge: CGFloat = 10
    public var onPress: () -> Void = {}
    private let icon: String?
    private var isPointedAt = false { didSet { if isPointedAt != oldValue { needsDisplay = true } } }

    /// The one of several that is so already.
    public var isChosen = false { didSet { if isChosen != oldValue { needsDisplay = true } } }

    public var words: String { didSet { if words != oldValue { setAccessibilityLabel(words); invalidateIntrinsicContentSize(); needsDisplay = true } } }

    public init(_ words: String, icon: String? = nil) {
        (self.words, self.icon) = (words, icon)
        super.init(frame: .zero)
        isBordered = false
        title = ""
        target = self
        action = #selector(press)
        focusRingType = .default
        setAccessibilityLabel(words)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    @objc private func press() { onPress() }
    public override var isFlipped: Bool { true }
    public override func mouseEntered(with event: NSEvent) { isPointedAt = true }
    public override func mouseExited(with event: NSEvent) { isPointedAt = false }

    private var text: NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return NSAttributedString(string: words, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium), .foregroundColor: isPointedAt || isChosen ? NSColor.labelColor : RowLook.quiet, .paragraphStyle: style])
    }
    private var lead: CGFloat { icon == nil ? 0 : 17 }
    public override var intrinsicContentSize: NSSize { NSSize(width: text.size().width.rounded(.up) + 1 + lead + 2 * Self.edge, height: Self.height) }
    public override var fittingSize: NSSize { intrinsicContentSize }

    private var shape: NSBezierPath { NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8) }
    public override func drawFocusRingMask() { shape.fill() }
    public override var focusRingMaskBounds: NSRect { bounds }

    public override func draw(_ dirty: NSRect) {
        if isHighlighted || isPointedAt {
            (isHighlighted ? NSColor.tertiarySystemFill : .quaternarySystemFill).setFill()
            shape.fill()
        }
        let color = isPointedAt ? NSColor.labelColor : RowLook.quiet, high = text.size().height
        if let icon, let sign = NSImage(systemSymbolName: icon, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold).applying(.init(paletteColors: [color]))) {
            sign.draw(
                in: NSRect(x: Self.edge, y: (bounds.midY - sign.size.height / 2).rounded(), width: sign.size.width, height: sign.size.height),
                from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil
            )
        }
        if isChosen {
            // So that it isn't said by a shade alone, and no word changes its width.
            PageColor.line.setFill()
            NSBezierPath(roundedRect: NSRect(x: Self.edge, y: bounds.midY + (high / 2).rounded() + 1, width: bounds.width - 2 * Self.edge, height: 2), xRadius: 1, yRadius: 1).fill()
        }
        text.draw(with: NSRect(x: Self.edge + lead, y: (bounds.midY - high / 2).rounded(), width: bounds.width - 2 * Self.edge - lead, height: high), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}
