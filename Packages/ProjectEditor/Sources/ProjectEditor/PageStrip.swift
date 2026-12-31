import AppKit
import ProjectSession

/// The strip above each of two pages. It says which one has the keyboard, names the chapter once its title is out of view,
/// and closes its page.
final class PageStrip: NSView {
    static let height: CGFloat = 24

    var onClose: () -> Void = {}
    let name = NSTextField(labelWithString: "")
    let closing = NSButton()
    let mark = ColorView()
    private let line = ColorView()
    private weak var page: SectionEditor?
    private(set) var isWritten = true
    private var isShown = false

    init(_ page: SectionEditor) {
        self.page = page
        super.init(frame: .zero)
        wantsLayer = true
        alphaValue = 0
        isHidden = true
        name.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        name.lineBreakMode = .byTruncatingTail
        name.alignment = .center
        name.alphaValue = 0
        // The page itself says which one it is.
        name.setAccessibilityElement(false)
        closing.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        closing.imagePosition = .imageOnly
        closing.bezelStyle = .accessoryBarAction
        closing.showsBorderOnlyWhileMouseInside = true
        closing.contentTintColor = .secondaryLabelColor
        closing.toolTip = "Close this page"
        closing.target = self
        closing.action = #selector(close)
        // The keyboard stays where the author writes.
        closing.refusesFirstResponder = true
        mark.color = PageColor.line
        mark.layer?.cornerRadius = 1
        mark.setAccessibilityElement(false)
        line.color = .separatorColor
        for view in [line, mark, name, closing] as [NSView] { addSubview(view) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor.textBackgroundColor.cgColor }

    override func layout() {
        super.layout()
        let top = bounds.height - Self.height, side: CGFloat = 40
        closing.frame = NSRect(x: 8, y: top - 1, width: 24, height: 24)
        let height = ceil(name.intrinsicContentSize.height)
        name.frame = NSRect(x: side, y: top + ((Self.height - height) / 2).rounded(), width: max(0, bounds.width - side * 2), height: height)
        line.frame = NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1)
        mark.frame = NSRect(x: 0, y: bounds.height - 2, width: bounds.width, height: 2)
    }

    // Nothing under the strip can be clicked through it.
    override func mouseDown(with event: NSEvent) { page?.focus() }

    @objc private func close() { onClose() }

    func show(isShown: Bool, isWritten: Bool, isAnimated: Bool) {
        if isShown { isHidden = false }
        self.isShown = isShown
        self.isWritten = isWritten
        change(isAnimated) { [self] in
            fade(self, to: isShown ? 1 : 0, $0)
            fade(mark, to: isWritten ? 1 : 0, $0)
        } then: { [weak self] in
            guard let self else { return }
            self.isHidden = !self.isShown
        }
        follow(isAnimated: isAnimated)
    }

    func follow(isAnimated: Bool) {
        guard let page else { return }
        name.stringValue = page.heading
        name.textColor = isWritten ? .labelColor : .secondaryLabelColor
        // The same chapter can be on both pages, so its name alone would not say which one goes.
        closing.setAccessibilityLabel(["Close \(page.side.isEmpty ? "page" : page.side)", page.heading].filter { !$0.isEmpty }.joined(separator: ", "))
        needsLayout = true
        change(isAnimated && !isHidden) { [self] in
            fade(name, to: page.isTitleInView ? 0 : 1, $0)
        }
    }

    private func fade(_ view: NSView, to alpha: CGFloat, _ isAnimated: Bool) {
        if isAnimated { view.animator().alphaValue = alpha } else { view.alphaValue = alpha }
    }

    private func change(_ isAnimated: Bool, _ body: @escaping (Bool) -> Void, then: (@MainActor @Sendable () -> Void)? = nil) {
        guard isAnimated, !Motion.isReduced, window?.isVisible == true else {
            body(false)
            then?()
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            Motion.settle(context, 0.22)
            body(true)
        } completionHandler: { MainActor.assumeIsolated { then?() } }
    }
}

/// A patch of one colour that follows light and dark.
final class ColorView: NSView {
    var color = NSColor.clear { didSet { needsDisplay = true } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = color.cgColor }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The hairline between two pages. It can be taken anywhere near it.
final class PageDivider: NSView {
    /// How far to each side of the line it can be taken.
    static let reach: CGFloat = 4

    /// Where the left page should end, in the room of both.
    var onDrag: (CGFloat) -> Void = { _ in }
    /// Both pages should be the same width.
    var onEven: () -> Void = {}
    var onStep: (CGFloat) -> Void = { _ in }
    private var grip: CGFloat = 0
    private let line = ColorView()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        line.color = .separatorColor
        addSubview(line)
        setAccessibilityElement(true)
        setAccessibilityRole(.splitter)
        setAccessibilityOrientation(.vertical)
        setAccessibilityLabel("Between the pages")
        setAccessibilityMinValue(0)
        setAccessibilityMaxValue(100)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func follow(share: CGFloat) { setAccessibilityValue(Int((share * 100).rounded())) }

    override func layout() {
        super.layout()
        line.frame = NSRect(x: Self.reach, y: 0, width: bounds.width - Self.reach * 2, height: bounds.height)
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .columnResize) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { return onEven() }
        grip = convert(event.locationInWindow, from: nil).x - Self.reach
    }

    override func mouseDragged(with event: NSEvent) {
        guard event.clickCount < 2, let superview else { return }
        onDrag(superview.convert(event.locationInWindow, from: nil).x - grip)
    }

    func fadeIn() {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = Motion.slide
        layer?.add(fade, forKey: "arrival")
    }

    override func accessibilityPerformIncrement() -> Bool {
        onStep(1)
        return true
    }

    override func accessibilityPerformDecrement() -> Bool {
        onStep(-1)
        return true
    }
}

/// Shows where a chapter that is being dragged would open.
final class DropTarget: NSView {
    let label = PillLabel()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        layer?.cornerRadius = 12
        layer?.borderWidth = 2
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.backgroundColor = PageColor.line.withAlphaComponent(0.1).cgColor
        layer?.borderColor = PageColor.line.cgColor
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        let size = label.size(in: bounds.width - 16)
        label.frame = NSRect(
            x: ((bounds.width - size.width) / 2).rounded(), y: ((bounds.height - size.height) / 2).rounded(),
            width: size.width, height: size.height
        )
    }

    /// - Parameter textSize: that of the page. Somebody who reads large letters there needs larger ones here.
    func show(_ name: String, at frame: NSRect, in view: NSView, textSize: CGFloat) {
        label.show(name, textSize: textSize)
        let isNew = superview == nil || alphaValue == 0
        if superview == nil { view.addSubview(self) }
        self.frame = frame.insetBy(dx: 8, dy: 8)
        needsLayout = true
        if isNew { fade(to: 1) }
    }

    func hide() { if superview != nil { fade(to: 0) } }

    private func fade(to alpha: CGFloat) {
        guard !Motion.isReduced, window?.isVisible == true else {
            alphaValue = alpha
            if alpha == 0 { removeFromSuperview() }
            return
        }
        if alpha == 1 { alphaValue = 0 }
        NSAnimationContext.runAnimationGroup { context in
            Motion.settle(context, 0.2)
            animator().alphaValue = alpha
        }
    }
}

/// A few words on a capsule in the accent colour, over whatever is behind them. It measures the words as it draws them, so
/// they have the same room on both sides, in every size and language. AppKit's label cut off the end of a last letter.
final class PillLabel: NSView {
    private var words = NSAttributedString()
    private var margin = NSSize.zero

    override var isFlipped: Bool { true }

    func show(_ text: String, textSize: CGFloat) {
        let size = max(NSFont.systemFontSize, (textSize * 0.76).rounded()), style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        style.alignment = .center
        words = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: NSColor.textBackgroundColor, .paragraphStyle: style,
        ])
        margin = NSSize(width: size.rounded(), height: (size * 0.45).rounded())
        needsDisplay = true
    }

    /// As wide as the words need, or as there is room for.
    func size(in width: CGFloat) -> NSSize {
        let size = words.size()
        return NSSize(width: min(ceil(size.width) + margin.width * 2, max(0, width)), height: ceil(size.height) + margin.height * 2)
    }

    override func draw(_ rect: NSRect) {
        PageColor.line.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        // A hair wider than measured, so rounding never cuts a letter. Being centred, it is the same on both sides.
        words.draw(with: bounds.insetBy(dx: margin.width - 1, dy: margin.height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}
