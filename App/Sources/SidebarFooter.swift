import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

/// The bottom of the sidebar: how many words there are, and which rows are shown. Small and grey, because it is there
/// to be looked for, not to be noticed.
///
/// It takes no part in drags. AppKit passes over a view that is registered for none and gives them to the list, which goes
/// on behind it and scrolls there (`DropOutline`). Registering this view would end that.
final class SidebarFooter: NSView {
    var onCount: () -> Void = {}
    var onShowAll: () -> Void = {}
    /// What the button at the right offers.
    var filters: () -> [NSMenuItem] = { [] }

    let count = FooterButton()
    private let filter = FooterButton()
    private let filterMark = LabelMark(), filterText = NSTextField(labelWithString: "")
    private let showAll = FooterButton()
    private let filterLine: NSStackView, all = NSStackView()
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
        showAll.show("Show all", color: .labelColor)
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
        // It finds shorter words for a narrow sidebar, and must not make the window wider before it could.
        count.setContentCompressionResistancePriority(.init(NSLayoutConstraint.Priority.windowSizeStayPut.rawValue - 1), for: .horizontal)
        count.setAccessibilityIdentifier("WordCount")
        count.setAccessibilityHelp("Shows more counts, and targets")
        filter.isHidden = true
        filter.imagePosition = .imageOnly
        filter.toolTip = "Show only one label"
        filter.setAccessibilityLabel("Show only one label")
        filter.setAccessibilityIdentifier("LabelFilter")
        filter.target = self
        filter.action = #selector(openFilters)
        count.fillsLine = true
        let countLine = NSStackView(views: [count, filter])
        countLine.spacing = 4

        for part in [filterLine, countLine] { all.addArrangedSubview(part) }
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

    static let inset: CGFloat = 8
    /// Digits of one width, so that the line stands still while the author writes.
    static var font: NSFont {
        .monospacedDigitSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .subheadline).pointSize, weight: .regular)
    }

    // MARK: A place of its own

    /// A row above the words, for a place in the window that is no part of the text. It can come and go.
    func add(_ row: NSView) {
        all.insertArrangedSubview(row, at: 0)
        row.widthAnchor.constraint(equalTo: all.widthAnchor).isActive = true
    }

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
        let room = bounds.width - Self.inset * 2 - (offersFilter ? filter.frame.width : 0) - 8
        count.show(FooterButton.width(of: words.text) <= room ? words.text : words.short)
        count.toolTip = words.spoken
        count.setAccessibilityLabel(words.spoken)
    }

    @objc private func openCount() { onCount() }

    // MARK: Labels

    /// Whether there are labels to choose from.
    var offersFilter = false {
        didSet {
            guard offersFilter != oldValue else { return }
            filter.isHidden = !offersFilter
            fitWords()
            guard offersFilter, words != nil else { return }
            filter.alphaValue = 0
            Motion.fade(filter, to: 1, 0.25)
        }
    }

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
        menu.unlessEmpty?.popUp(positioning: menu.items.last, at: NSPoint(x: 0, y: filter.isFlipped ? 0 : filter.bounds.height), in: filter)
    }
}

/// Words or a symbol without a frame, until the pointer is there.
class FooterButton: NSButton {
    static let padding: CGFloat = 6

    init(height: CGFloat = 24) {
        super.init(frame: .zero)
        isBordered = false
        focusRingType = .default
        title = ""
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: height).isActive = true
        setContentCompressionResistancePriority(.required, for: .horizontal)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private var shown: (words: String, color: NSColor)?
    /// As wide as there is room, whatever it says. The words change by themselves, and a button that shrinks to them slips out
    /// from under the pointer in the middle of a click.
    var fillsLine = false {
        didSet {
            alignment = fillsLine ? .left : .center
            setContentHuggingPriority(fillsLine ? .init(1) : .defaultLow, for: .horizontal)
        }
    }
    private var isPointedAt = false { didSet { if isPointedAt != oldValue { needsDisplay = true } } }
    override func mouseEntered(with event: NSEvent) { isPointedAt = true }
    override func mouseExited(with event: NSEvent) { isPointedAt = false }

    private static func text(_ words: String, _ color: NSColor = RowLook.quiet) -> NSAttributedString {
        NSAttributedString(string: words, attributes: [
            .font: SidebarFooter.font, .foregroundColor: color,
        ])
    }

    static func width(of words: String) -> CGFloat { text(words).size().width.rounded(.up) + padding * 2 }

    func show(_ words: String, color: NSColor = RowLook.quiet) {
        // The button adds to what it is given, so that can't be compared. This is also asked during layout.
        guard shown?.words != words || shown?.color != color else { return }
        shown = (words, color)
        let text = NSMutableAttributedString(attributedString: Self.text(words, color))
        if fillsLine {
            // Where they are in a button that is just as wide as its words.
            let start = NSMutableParagraphStyle()
            start.firstLineHeadIndent = Self.padding
            text.addAttribute(.paragraphStyle, value: start, range: NSRange(location: 0, length: text.length))
        }
        attributedTitle = text
        invalidateIntrinsicContentSize()
    }

    override var intrinsicContentSize: NSSize {
        var size = super.intrinsicContentSize
        if image == nil { size.width = Self.width(of: attributedTitle.string) }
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
