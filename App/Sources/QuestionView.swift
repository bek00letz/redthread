import AppKit
import ProjectEditor
import ProjectSession
import StoryCards
import StoryReading

/// One question at the foot of a card, which starts from the author's own sentences. It is only there while there is one,
/// says nothing of how many there are, and asks for no answer.
final class QuestionView: NSView {
    var onGo: (StoryCard.Place) -> Void = { _ in }
    var onAnswer: (CardQuestion, Reply) -> Void = { _, _ in }
    var textSize = PageLook.usualSize {
        didSet {
            guard textSize != oldValue, let question else { return }
            self.question = nil
            show(question, isAtOnce: true)
        }
    }

    private(set) var question: CardQuestion?
    private let edge = NSBox(), scroll = NSScrollView(), stack = FlippedStack(), words = NSTextField(wrappingLabelWithString: "")
    private let remark = NSTextField(wrappingLabelWithString: "These words were just changed. They are being read again.")
    private var none: NSLayoutConstraint?

    init() {
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Question")
        edge.boxType = .separator
        words.font = .systemFont(ofSize: NSFont.preferredFont(forTextStyle: .body).pointSize, weight: .medium)
        words.isSelectable = false
        words.setAccessibilityIdentifier("CardQuestion")
        remark.font = .preferredFont(forTextStyle: .subheadline)
        remark.textColor = RowLook.quiet
        remark.isSelectable = false
        for label in [words, remark] {
            label.setContentCompressionResistancePriority(.init(1), for: .horizontal)
            label.setContentHuggingPriority(.init(1), for: .horizontal)
        }
        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = 8
        stack.detachesHiddenViews = true
        stack.edgeInsets = NSEdgeInsets(top: 12, left: PanelHeading.margin, bottom: 14, right: PanelHeading.margin)
        scroll.documentView = stack
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.automaticallyAdjustsContentInsets = false
        for part in [scroll, edge, stack] as [NSView] { part.translatesAutoresizingMaskIntoConstraints = false }
        for part in [scroll, edge] as [NSView] { addSubview(part) }
        let asHighAsNeeded = scroll.heightAnchor.constraint(equalTo: stack.heightAnchor)
        asHighAsNeeded.priority = .defaultHigh
        let none = heightAnchor.constraint(equalToConstant: 0)
        self.none = none
        let top = scroll.topAnchor.constraint(equalTo: edge.bottomAnchor), bottom = scroll.bottomAnchor.constraint(equalTo: bottomAnchor)
        bottom.priority = .init(999)
        NSLayoutConstraint.activate([
            edge.topAnchor.constraint(equalTo: topAnchor), edge.leadingAnchor.constraint(equalTo: leadingAnchor), edge.trailingAnchor.constraint(equalTo: trailingAnchor),
            top, bottom, asHighAsNeeded, none,
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor), scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor), stack.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
        ])
        clipsToBounds = true
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ new: CardQuestion?, isAtOnce: Bool) {
        guard new != question else { return }
        let isAnother = new?.id != question?.id
        question = new
        remark.isHidden = true
        if let new { fill(new) }
        guard isAnother else { return }
        scroll.contentView.scroll(to: .zero)
        let isSeen = !isAtOnce && window?.isVisible == true && !Motion.isReduced
        isHidden = new == nil
        none?.isActive = new == nil
        guard isSeen, new != nil else { return alphaValue = 1 }
        alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            Motion.settle(context, 0.25)
            animator().alphaValue = 1
        }
    }

    private func fill(_ new: CardQuestion) {
        words.stringValue = new.words
        let quotes = new.quotes.map { quote in
            let view = QuoteView(quote, textSize)
            view.onPress = { [weak self] in self?.onGo(quote.place) }
            return view
        }
        let answers = ButtonFlow(new.answers.map { answer in
            let button = AnswerButton(title: answer.title, target: nil, action: nil)
            button.controlSize = .regular
            button.onPress = { [weak self] in self?.onAnswer(new, answer.reply) }
            return button
        }, spacing: 6)
        let off = ButtonFlow(new.puttingOff.map { answer in
            let button = PuttingOffButton()
            button.show(answer.title)
            button.toolTip = answer.reply == .later ? "It may come back in a week" : "Never asked again"
            button.onPress = { [weak self] in self?.onAnswer(new, answer.reply) }
            return button
        }, spacing: 2)
        off.outset = FooterButton.padding
        stack.setViews(quotes + [words, remark, answers, off], in: .top)
        stack.setCustomSpacing(4, after: answers)
    }

    /// The answer could not be kept, because its words are other ones by now.
    func sayWordsChanged() {
        remark.isHidden = false
        NSAccessibility.post(element: remark, notification: .layoutChanged)
    }

    var hasKeyboard: Bool { (window?.firstResponder as? NSView)?.isDescendant(of: self) == true }

    /// - Returns: false if there is no question to answer.
    func focus() -> Bool {
        guard question != nil, let first = (stack.views.compactMap { $0 as? ButtonFlow }).first?.buttons.first else { return false }
        return window?.makeFirstResponder(first) ?? false
    }
}

private final class FlippedStack: NSStackView {
    override var isFlipped: Bool { true }
}

private final class AnswerButton: NSButton {
    var onPress: () -> Void = {} { didSet { (target, action) = (self, #selector(press)) } }
    @objc private func press() { if !NSEvent.isSecondClick { onPress() } }
}

private final class PuttingOffButton: FooterButton {
    var onPress: () -> Void = {} { didSet { (target, action) = (self, #selector(press)) } }
    @objc private func press() { if !NSEvent.isSecondClick { onPress() } }
}

/// Buttons one after the other, on as many lines as they need. Two options can have long names, and the panel is narrow.
final class ButtonFlow: NSView {
    let buttons: [NSButton]
    private let spacing: CGFloat
    /// How far the words of the first button are from its edge, so that they line up with what is above.
    var outset: CGFloat = 0
    private var fittedHeight: CGFloat = 0

    init(_ buttons: [NSButton], spacing: CGFloat) {
        self.buttons = buttons
        self.spacing = spacing
        super.init(frame: .zero)
        for button in buttons {
            button.translatesAutoresizingMaskIntoConstraints = true
            addSubview(button)
        }
        setContentHuggingPriority(.required, for: .vertical)
        setContentCompressionResistancePriority(.required, for: .vertical)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: fittedHeight) }

    override func layout() {
        super.layout()
        var x = -outset, y: CGFloat = 0, high: CGFloat = 0
        for button in buttons {
            let size = button.fittingSize, width = min(size.width, bounds.width + outset)
            if x > -outset, x + width > bounds.width + outset { (x, y) = (-outset, y + high + spacing) }
            let isMirrored = userInterfaceLayoutDirection == .rightToLeft
            button.frame = NSRect(x: isMirrored ? bounds.width - x - width : x, y: y, width: width, height: size.height)
            x += width + spacing
            high = max(high, size.height)
        }
        if y + high != fittedHeight {
            fittedHeight = y + high
            invalidateIntrinsicContentSize()
        }
    }
}

/// A sentence of the author's with the words in question marked, and the chapter it is in. Pressing it goes there.
final class QuoteView: NSView {
    var onPress: () -> Void = {}
    private let label = NSTextField(wrappingLabelWithString: ""), line = NSTextField(labelWithString: "")
    private var isPointedAt = false { didSet { if isPointedAt != oldValue { needsDisplay = true } } }
    private var isPressed = false { didSet { if isPressed != oldValue { needsDisplay = true } } }
    private static let air: CGFloat = 6

    init(_ quote: CardQuestion.Quote, _ textSize: CGFloat) {
        super.init(frame: .zero)
        let size = max(14, (textSize * 0.82).rounded()), text = NSMutableAttributedString()
        func add(_ words: String, _ isMarked: Bool = false) {
            var look: [NSAttributedString.Key: Any] = [
                .font: PageLook.font(size, weight: isMarked ? .semibold : .regular), .foregroundColor: NSColor.labelColor,
            ]
            // Not a matter of weight alone.
            if isMarked { look[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            text.append(NSAttributedString(string: words, attributes: look))
        }
        add(quote.sentence.before)
        add(quote.sentence.words, true)
        add(quote.sentence.after)
        label.attributedStringValue = text
        label.maximumNumberOfLines = 5
        label.cell?.truncatesLastVisibleLine = true
        label.toolTip = text.string
        line.stringValue = quote.place.chapter
        line.font = .preferredFont(forTextStyle: .subheadline)
        line.textColor = RowLook.quiet
        line.lineBreakMode = .byTruncatingTail
        for part in [label, line] {
            part.isSelectable = false
            part.isSpoken = false
            part.setContentCompressionResistancePriority(.init(1), for: .horizontal)
            part.setContentHuggingPriority(.init(1), for: .horizontal)
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor), label.leadingAnchor.constraint(equalTo: leadingAnchor), label.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 2), line.bottomAnchor.constraint(equalTo: bottomAnchor),
            line.leadingAnchor.constraint(equalTo: leadingAnchor), line.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("\(text.string), \(quote.place.chapter)")
        setAccessibilityHelp("Goes to these words")
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func accessibilityPerformPress() -> Bool {
        onPress()
        return true
    }

    /// The highlight is a little larger than the words, which stay in line with everything else.
    private var shape: NSBezierPath { NSBezierPath(roundedRect: bounds.insetBy(dx: -Self.air, dy: -4), xRadius: 6, yRadius: 6) }
    override var clipsToBounds: Bool { get { false } set {} }

    override func draw(_ dirtyRect: NSRect) {
        guard isPointedAt || isPressed else { return }
        (isPressed ? NSColor.tertiarySystemFill : .quaternarySystemFill).setFill()
        shape.fill()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { false }
    override func mouseEntered(with event: NSEvent) { isPointedAt = true }
    override func mouseExited(with event: NSEvent) { isPointedAt = false }
    override func mouseDown(with event: NSEvent) { isPressed = true }
    override func mouseDragged(with event: NSEvent) { isPressed = bounds.contains(convert(event.locationInWindow, from: nil)) }
    override func mouseUp(with event: NSEvent) {
        if isPressed { onPress() }
        isPressed = false
    }

    // With the keyboard it is a button like the others.
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { NSApp.isFullKeyboardAccessEnabled }
    override var focusRingMaskBounds: NSRect { bounds.insetBy(dx: -Self.air, dy: -4) }
    override func drawFocusRingMask() { shape.fill() }
    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == " " || event.specialKey == .carriageReturn { onPress() } else { super.keyDown(with: event) }
    }
}
