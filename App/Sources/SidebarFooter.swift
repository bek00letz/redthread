import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

/// The bottom of the sidebar: how many words there are, and which rows are shown. Small and grey, because it is there
/// to be looked for, not to be noticed.
final class SidebarFooter: NSView {
    var onCount: () -> Void = {}
    var onShowAll: () -> Void = {}
    /// What the button at the right offers.
    var filters: () -> [NSMenuItem] = { [] }

    let count = FooterButton()
    private let filter = FooterButton()
    private let filterMark = LabelMark(), filterText = NSTextField(labelWithString: "")
    private let showAll = FooterButton()
    private let filterLine: NSStackView
    private var words: WordLine?

    override init(frame: NSRect) {
        filterLine = NSStackView(views: [filterMark, filterText, showAll])
        super.init(frame: frame)
        let line = NSBox()
        line.boxType = .separator

        filterText.font = Self.font
        filterText.textColor = RowLook.quiet
        filterText.lineBreakMode = .byTruncatingMiddle
        filterText.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        filterText.setContentHuggingPriority(.init(1), for: .horizontal)
        showAll.show("Show all", isStrong: true)
        showAll.target = self
        showAll.action = #selector(endFilter)
        showAll.setAccessibilityLabel("Show all rows")
        showAll.setAccessibilityIdentifier("EndFilter")
        filterLine.spacing = 0
        filterLine.isHidden = true
        filterLine.edgeInsets = NSEdgeInsets(top: 0, left: FooterButton.padding, bottom: 0, right: 0)

        count.alphaValue = 0
        count.target = self
        count.action = #selector(openCount)
        count.setAccessibilityIdentifier("WordCount")
        count.setAccessibilityHelp("Shows more counts, and targets")
        filter.imagePosition = .imageOnly
        filter.toolTip = "Show only one label"
        filter.setAccessibilityLabel("Show only one label")
        filter.setAccessibilityIdentifier("LabelFilter")
        filter.target = self
        filter.action = #selector(openFilters)
        // The sign that the book is being read for the first time goes between the two (docs/DESIGN.md).
        let space = NSView()
        space.setContentHuggingPriority(.init(1), for: .horizontal)
        let countLine = NSStackView(views: [count, space, filter])
        countLine.spacing = 4

        let all = NSStackView(views: [filterLine, countLine])
        all.orientation = .vertical
        all.spacing = 0
        all.translatesAutoresizingMaskIntoConstraints = false
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        addSubview(all)
        NSLayoutConstraint.activate([
            line.topAnchor.constraint(equalTo: topAnchor),
            line.leadingAnchor.constraint(equalTo: leadingAnchor), line.trailingAnchor.constraint(equalTo: trailingAnchor),
            all.topAnchor.constraint(equalTo: line.bottomAnchor, constant: 4),
            all.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            all.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.inset),
            all.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.inset),
            filterLine.widthAnchor.constraint(equalTo: all.widthAnchor), countLine.widthAnchor.constraint(equalTo: all.widthAnchor),
            filterLine.heightAnchor.constraint(equalToConstant: 26), countLine.heightAnchor.constraint(equalToConstant: 26),
            filterMark.widthAnchor.constraint(equalToConstant: LabelMark.room),
            filterMark.heightAnchor.constraint(equalToConstant: 16),
            filter.widthAnchor.constraint(equalToConstant: 28),
        ])
        showFilter(nil, isAnimated: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// The rows of a long list pass behind it.
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = RowLook.tint.cgColor }

    private static let inset: CGFloat = 8
    /// Digits of one width, so that the line stands still while the author writes.
    static var font: NSFont {
        .monospacedDigitSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .subheadline).pointSize, weight: .regular)
    }

    // MARK: Dragging

    /// The list, which goes on behind the footer. What is dragged over the footer is dragged over the list, so that it
    /// scrolls at the edge of the window, as every list does. AppKit would stop at the footer.
    weak var behind: NSView? { didSet { registerForDraggedTypes(behind?.registeredDraggedTypes ?? []) } }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { behind?.draggingEntered(sender) ?? [] }
    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation { behind?.draggingUpdated(sender) ?? [] }
    override func draggingExited(_ sender: (any NSDraggingInfo)?) { behind?.draggingExited(sender) }
    override func draggingEnded(_ sender: any NSDraggingInfo) { behind?.draggingEnded(sender) }
    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool { behind?.prepareForDragOperation(sender) ?? false }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool { behind?.performDragOperation(sender) ?? false }
    override func concludeDragOperation(_ sender: (any NSDraggingInfo)?) { behind?.concludeDragOperation(sender) }
    override func updateDraggingItemsForDrag(_ sender: (any NSDraggingInfo)?) { behind?.updateDraggingItemsForDrag(sender) }
    override func wantsPeriodicDraggingUpdates() -> Bool { behind?.wantsPeriodicDraggingUpdates() ?? true }

    // MARK: Words

    func show(_ words: WordLine) {
        let isFirst = self.words == nil
        self.words = words
        fitWords()
        guard isFirst else { return }
        // Counting a long book for the first time takes a moment.
        NSAnimationContext.runAnimationGroup { context in
            Motion.settle(context, Motion.isReduced ? 0 : 0.25)
            count.animator().alphaValue = 1
        }
    }

    override func layout() {
        super.layout()
        fitWords()
    }

    private func fitWords() {
        guard let words else { return }
        let room = bounds.width - Self.inset * 2 - filter.frame.width - 8
        count.show(FooterButton.width(of: words.text) <= room ? words.text : words.short)
        count.toolTip = words.spoken
        count.setAccessibilityLabel(words.spoken)
    }

    @objc private func openCount() { onCount() }

    // MARK: Labels

    /// Says that only some rows are shown, for as long as that is so.
    func showFilter(_ label: SceneLabel?, isAnimated: Bool) {
        filter.image = NSImage(
            systemSymbolName: label == nil ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill",
            accessibilityDescription: nil
        )?.withSymbolConfiguration(.init(textStyle: .body))
        filter.contentTintColor = label == nil ? RowLook.quiet : PageColor.line
        if let label {
            filterMark.label = label
            filterText.stringValue = "Only “\(label.name.string)”"
            filterText.toolTip = "Rows can’t be moved while only some of them are shown"
        }
        guard filterLine.isHidden != (label == nil) else { return }
        NSAnimationContext.runAnimationGroup { context in
            Motion.settle(context, isAnimated ? 0.25 : 0)
            context.allowsImplicitAnimation = isAnimated
            filterLine.isHidden = label == nil
            if isAnimated { superview?.layoutSubtreeIfNeeded() }
        }
    }

    @objc private func endFilter() { onShowAll() }

    @objc private func openFilters() {
        let menu = NSMenu(title: "Labels")
        menu.items = filters()
        menu.popUp(positioning: menu.items.last, at: NSPoint(x: 0, y: filter.isFlipped ? 0 : filter.bounds.height), in: filter)
    }
}

/// Words or a symbol without a frame, until the pointer is there.
final class FooterButton: NSButton {
    static let padding: CGFloat = 6

    init() {
        super.init(frame: .zero)
        isBordered = false
        focusRingType = .default
        title = ""
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 24).isActive = true
        setContentCompressionResistancePriority(.required, for: .horizontal)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private var isPointedAt = false { didSet { if isPointedAt != oldValue { needsDisplay = true } } }
    override func mouseEntered(with event: NSEvent) { isPointedAt = true }
    override func mouseExited(with event: NSEvent) { isPointedAt = false }

    private static func text(_ words: String, isStrong: Bool = false) -> NSAttributedString {
        NSAttributedString(string: words, attributes: [
            .font: SidebarFooter.font, .foregroundColor: isStrong ? NSColor.labelColor : RowLook.quiet,
        ])
    }

    static func width(of words: String) -> CGFloat { text(words).size().width.rounded(.up) + padding * 2 }

    func show(_ words: String, isStrong: Bool = false) {
        guard attributedTitle.string != words else { return }
        attributedTitle = Self.text(words, isStrong: isStrong)
        invalidateIntrinsicContentSize()
    }

    override var intrinsicContentSize: NSSize {
        var size = super.intrinsicContentSize
        if image == nil { size.width = attributedTitle.size().width.rounded(.up) + Self.padding * 2 }
        return size
    }

    private var shape: NSBezierPath { NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6) }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { shape.fill() }

    override func draw(_ dirtyRect: NSRect) {
        if isHighlighted || isPointedAt {
            (isHighlighted ? NSColor.tertiarySystemFill : .quaternarySystemFill).setFill()
            shape.fill()
        }
        super.draw(dirtyRect)
    }
}
