import AppKit
import ProjectEditor
import ProjectSession
import StoryCards
import StoryReading

/// One question at the foot of a card, which starts from the author's own sentences. It is only there while there is one,
/// says nothing of how many there are, and asks for no answer. The × is for not wanting it, whatever the reason.
final class QuestionView: NSView {
    var onGo: (CardQuestion.Quote) -> Void = { _ in }
    var onAnswer: (CardQuestion, Reply) -> Void = { _, _ in }
    /// What else can be said about these sentences, for a right click on them.
    var more: () -> [NSMenuItem] = { [] }
    var textSize = PageLook.usualSize {
        didSet {
            guard textSize != oldValue, let question else { return }
            self.question = nil
            show(question, others, isAtOnce: true)
        }
    }

    private(set) var question: CardQuestion?
    private var others: CardChoices?
    private let edge = NSBox(), scroll = MarginScroll(), stack = FlippedStack(), words = NSTextField(wrappingLabelWithString: "")
    private let remark = NSTextField(wrappingLabelWithString: "These words were just changed. They are being read again.")
    private let close = CloseButton()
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
        close.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 11, weight: .medium))
        close.imagePosition = .imageOnly
        close.contentTintColor = RowLook.quiet
        close.toolTip = "Don’t ask this again"
        close.onPress = { [weak self] in
            guard let self, let question else { return }
            onAnswer(question, question.dismissal.reply)
        }
        for part in [scroll, edge, stack, close] as [NSView] { part.translatesAutoresizingMaskIntoConstraints = false }
        for part in [scroll, edge, close] as [NSView] { addSubview(part) }
        let asHighAsNeeded = scroll.heightAnchor.constraint(equalTo: stack.heightAnchor)
        asHighAsNeeded.priority = .defaultHigh
        let none = heightAnchor.constraint(equalToConstant: 0)
        self.none = none
        let top = scroll.topAnchor.constraint(equalTo: edge.bottomAnchor), bottom = scroll.bottomAnchor.constraint(equalTo: bottomAnchor)
        bottom.priority = .init(999)
        NSLayoutConstraint.activate([
            edge.topAnchor.constraint(equalTo: topAnchor), edge.leadingAnchor.constraint(equalTo: leadingAnchor), edge.trailingAnchor.constraint(equalTo: trailingAnchor),
            top, bottom, asHighAsNeeded, none,
            // In the column of the "…" beside the name.
            close.topAnchor.constraint(equalTo: edge.bottomAnchor, constant: 6),
            close.trailingAnchor.constraint(equalTo: trailingAnchor, constant: FooterButton.padding - PanelHeading.margin),
            close.widthAnchor.constraint(equalToConstant: CloseButton.size),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor), scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor), stack.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
        ])
        clipsToBounds = true
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// - Parameter others: who else can be the answer, for a question that asks who.
    func show(_ new: CardQuestion?, _ others: CardChoices? = nil, isAtOnce: Bool) {
        guard new != question || others != self.others else { return }
        let isAnother = new?.id != question?.id
        (question, self.others) = (new, others)
        remark.isHidden = true
        if let new { fill(new) }
        guard isAnother else { return }
        let isSeen = !isAtOnce && window?.isVisible == true && !Motion.isReduced
        let animated = { (seconds: Double) in Motion.settle(NSAnimationContext.current, isSeen ? seconds : 0) }
        guard new != nil else {
            // The place closes, and the facts above get the room.
            return NSAnimationContext.runAnimationGroup { context in
                context.allowsImplicitAnimation = isSeen
                animated(0.3)
                none?.isActive = true
                (isSeen ? animator() : self).alphaValue = 0
                if isSeen { superview?.layoutSubtreeIfNeeded() }
            } completionHandler: { [weak self] in
                MainActor.assumeIsolated { if self?.question == nil { self?.isHidden = true } }
            }
        }
        scroll.contentView.scroll(to: .zero)
        isHidden = false
        none?.isActive = false
        alphaValue = isSeen ? 0 : 1
        guard isSeen else { return }
        NSAnimationContext.runAnimationGroup { _ in
            animated(0.25)
            animator().alphaValue = 1
        }
    }

    private func fill(_ new: CardQuestion) {
        words.stringValue = new.words
        close.setAccessibilityLabel(new.dismissal.title)
        let quotes = new.quotes.enumerated().map { index, quote in
            // The first one leaves room for the ×.
            let view = QuoteView(quote, textSize, inset: index == 0 ? CloseButton.size - FooterButton.padding + 4 : 0)
            view.onPress = { [weak self] in self?.onGo(quote) }
            view.more = { [weak self] in self?.more() ?? [] }
            return view
        }
        // It may be fading away already.
        let answer: @MainActor (Reply) -> Void = { [weak self] reply in if self?.question == new { self?.onAnswer(new, reply) } }
        var buttons = new.answers.map { one in AnswerButton(one.title) { _ in answer(one.reply) } }
        if let others {
            buttons.append(AnswerButton(others.title) { button in
                @MainActor func items(_ some: [CardChoices.Choice]) -> [NSMenuItem] { some.map { one in .doing(one.name) { answer(.one(one.id)) } } }
                let line: [NSMenuItem] = others.likely.isEmpty || others.others.isEmpty ? [] : [.separator()]
                NSMenu.open(items(others.likely) + line + items(others.others), below: button, isAbove: true)
            })
        }
        let answers = ButtonFlow(buttons, spacing: 6)
        stack.setViews(quotes + [words, remark, answers], in: .top)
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
    private let onPress: @MainActor (NSButton) -> Void

    init(_ title: String, _ onPress: @escaping @MainActor (NSButton) -> Void) {
        self.onPress = onPress
        super.init(frame: .zero)
        self.title = title
        bezelStyle = .rounded
        setButtonType(.momentaryPushIn)
        controlSize = .regular
        (target, action) = (self, #selector(press))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    @objc private func press() { if !NSEvent.isSecondClick { onPress(self) } }
}

private final class CloseButton: FooterButton {
    static let size: CGFloat = 28
    init() { super.init(height: Self.size) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    var onPress: () -> Void = {} { didSet { (target, action) = (self, #selector(press)) } }
    @objc private func press() { if !NSEvent.isSecondClick { onPress() } }
}

/// Buttons one after the other, on as many lines as they need. Two options can have long names, and the panel is narrow.
final class ButtonFlow: NSView {
    let buttons: [NSButton]
    private let spacing: CGFloat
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
        var x: CGFloat = 0, y: CGFloat = 0, high: CGFloat = 0
        for button in buttons {
            let size = button.fittingSize, width = min(size.width, bounds.width)
            if x > 0, x + width > bounds.width { (x, y) = (0, y + high + spacing) }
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
    var more: () -> [NSMenuItem] = { [] }
    private let label = CutLabel(wrappingLabelWithString: ""), line = CutLabel(labelWithString: "")
    private var isPointedAt = false { didSet { if isPointedAt != oldValue { needsDisplay = true } } }
    private var isPressed = false { didSet { if isPressed != oldValue { needsDisplay = true } } }
    private static let air: CGFloat = 6

    init(_ quote: CardQuestion.Quote, _ textSize: CGFloat, inset: CGFloat) {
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
        label.whole = text.string
        let below = [quote.concluded, quote.place.chapter].compactMap { $0 }
        line.usesSingleLineMode = false
        line.maximumNumberOfLines = below.count
        line.stringValue = below.joined(separator: "\n")
        line.whole = line.stringValue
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
            label.topAnchor.constraint(equalTo: topAnchor), label.leadingAnchor.constraint(equalTo: leadingAnchor), label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
            line.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 2), line.bottomAnchor.constraint(equalTo: bottomAnchor),
            line.leadingAnchor.constraint(equalTo: leadingAnchor), line.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(([text.string] + below).joined(separator: ", "))
        setAccessibilityHelp("Goes to these words")
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func accessibilityPerformPress() -> Bool {
        onPress()
        return true
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.items = more()
        return menu.unlessEmpty
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? { NSAccessibilityCustomAction.doing(more()) }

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
    override var canBecomeKeyView: Bool { NSApp.isFullKeyboardAccessEnabled && !isHiddenOrHasHiddenAncestor }
    override var focusRingMaskBounds: NSRect { bounds.insetBy(dx: -Self.air, dy: -4) }
    override func drawFocusRingMask() { shape.fill() }
    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == " " || event.specialKey == .carriageReturn { onPress() } else { super.keyDown(with: event) }
    }
}
