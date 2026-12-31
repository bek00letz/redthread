import AppKit
import ProjectEditor
import ProjectSession

/// The question, where it comes from, the note, and what can be done, below each other in the middle of the page.
final class AskMeColumn: NSView {
    let question = NSTextField(wrappingLabelWithString: ""), nothing = NSTextField(wrappingLabelWithString: "No questions yet. They come as the book grows.")
    let place = PlaceButton(), another = QuietButton("Another question"), never = QuietButton("", icon: "xmark"), done = QuietButton("Done")
    var note: NSView? { didSet { oldValue?.removeFromSuperview(); if let note { addSubview(note, positioned: .below, relativeTo: another) } } }
    var scale: CGFloat = 1 { didSet { if scale != oldValue { dress() } } }
    private var isAsking = false
    /// Of the question.
    private var font = NSFont.systemFont(ofSize: 28)

    static let widest: CGFloat = 560

    init() {
        super.init(frame: .zero)
        question.cell?.truncatesLastVisibleLine = true
        question.allowsExpansionToolTips = true
        question.setAccessibilitySubrole(.init(rawValue: "AXHeading"))
        question.setAccessibilityIdentifier("AskMeQuestion")
        nothing.alignment = .center
        nothing.textColor = RowLook.quiet
        nothing.setAccessibilityIdentifier("AskMeNothing")
        another.keyEquivalent = "\r"
        another.keyEquivalentModifierMask = .command
        another.toolTip = "Another question (⌘↩)"
        for label in [question, nothing] { label.isSelectable = false }
        for part in [question, place, another, never, done, nothing] as [NSView] { addSubview(part) }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Ask me something")
        dress()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    /// For Escape while there is nothing to write in.
    override var acceptsFirstResponder: Bool { !isAsking }

    /// - Parameters:
    ///   - asked: nil when there is nothing to ask.
    ///   - place: what the chapter is called.
    ///   - fades: not for the same question with another name in it.
    func show(_ asked: (words: String, sentence: QuotedSentence?, who: String?)?, place name: String, mayAskAnother: Bool, fades: Bool = true) {
        isAsking = asked != nil
        nothing.isHidden = isAsking
        for part in [question, place, note].compactMap(\.self) as [NSView] { part.isHidden = !isAsking }
        another.isHidden = !mayAskAnother
        never.isHidden = asked?.who == nil
        if let asked {
            question.stringValue = asked.words
            place.show(asked.sentence, name)
            never.words = asked.who.map { "Don’t ask about \($0)" } ?? ""
        }
        dress()
        guard fades, window?.isVisible == true else { return }
        for part in [question, place, nothing] as [NSView] where !part.isHidden {
            part.alphaValue = 0
            NSAnimationContext.runAnimationGroup { context in
                Motion.settle(context, Motion.isReduced ? 0.15 : 0.28)
                part.animator().alphaValue = 1
            }
        }
    }

    private func dress() {
        // The words of the author can be of any length. What is long is set smaller, so that the note keeps its place.
        let size = question.stringValue.count > 90 ? 20 : 28.0
        font = .systemFont(ofSize: (size * scale).rounded(), weight: .semibold)
        question.attributedStringValue = NSAttributedString(string: question.stringValue, attributes: [
            .font: font, .kern: -0.3, .foregroundColor: NSColor.labelColor,
        ])
        nothing.font = .systemFont(ofSize: (17 * scale).rounded())
        place.scale = scale
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let safe = safeAreaInsets, room = NSRect(x: safe.left, y: safe.top, width: bounds.width - safe.left - safe.right, height: bounds.height - safe.top - safe.bottom)
        let side: CGFloat = room.width < 520 ? 24 : 40, width = max(min(room.width - 2 * side, Self.widest * max(scale, 1)), 160), left = (room.midX - width / 2).rounded()
        func high(_ label: NSTextField) -> CGFloat { (label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude)).height ?? 0).rounded(.up) }

        // The way out is always there, at the end of the row that is there anyway.
        let end = done.fittingSize.width, buttons = [another, never].filter { !$0.isHidden }, height = QuietButton.height
        let gap: CGFloat = 8, inARow = buttons.reduce(0) { $0 + $1.fittingSize.width + gap } + end <= width
        let foot = inARow ? height : height * CGFloat(buttons.count) + gap * CGFloat(buttons.count - 1)

        guard isAsking else {
            let tall = high(nothing), top = room.minY + ((room.height - tall - 20 - height) * 0.42).rounded()
            nothing.frame = NSRect(x: left, y: top, width: width, height: tall)
            done.frame = NSRect(x: (room.midX - end / 2).rounded(), y: top + tall + 20, width: end, height: height)
            return
        }
        let from = place.height(for: width), least: CGFloat = 88, besides = 12 + from + 24 + 12 + foot
        // In a low window a long question shows fewer lines, and never pushes the note or the way out past the edge.
        let lines = min(max(Int((room.height - besides - least - 32) / NSLayoutManager().defaultLineHeight(for: font)), 1), 6)
        if question.maximumNumberOfLines != lines { question.maximumNumberOfLines = lines }
        let words = high(question), others = words + besides
        // It gives way first where the window is low, and so does the air above.
        let paper = min(max(room.height - others - 48, least), (190 * scale).rounded())
        let top = room.minY + max(((room.height - others - paper) * 0.38).rounded(), 16)
        question.frame = NSRect(x: left - 2, y: top, width: width + 4, height: words)
        // The words stand in line with the question, and the ground behind them reaches further out.
        place.frame = NSRect(x: left - PlaceButton.edge, y: question.frame.maxY + 12, width: width + 2 * PlaceButton.edge, height: from)
        note?.frame = NSRect(x: left, y: place.frame.maxY + 24, width: width, height: paper)
        var y = top + words + 12 + from + 24 + paper + 12, x = left - QuietButton.edge
        done.frame = NSRect(x: left + width - end + QuietButton.edge, y: y, width: end, height: height)
        for button in buttons {
            let wide = min(button.fittingSize.width, width)
            button.frame = NSRect(x: x, y: y, width: wide, height: height)
            if inARow { x += wide + gap } else { y += height + gap }
        }
    }
}

/// The sentence a question comes from, and where it stands. It leads there.
final class PlaceButton: NSButton {
    static let edge: CGFloat = 12
    var onPress: () -> Void = {}
    var scale: CGFloat = 1 { didSet { if scale != oldValue { needsDisplay = true } } }
    private var sentence: QuotedSentence?, name = ""
    private var isPointedAt = false { didSet { if isPointedAt != oldValue { needsDisplay = true } } }
    private static let lines = 4

    init() {
        super.init(frame: .zero)
        isBordered = false
        title = ""
        target = self
        action = #selector(press)
        focusRingType = .default
        toolTip = "Go there"
        setAccessibilityIdentifier("AskMePlace")
        setAccessibilityHelp("Goes there")
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ new: QuotedSentence?, _ name: String) {
        (sentence, self.name) = (new, name)
        setAccessibilityLabel([sentence?.spoken, name].compactMap(\.self).joined(separator: ", "))
        needsDisplay = true
    }

    @objc private func press() { onPress() }
    override var isFlipped: Bool { true }
    override func mouseEntered(with event: NSEvent) { isPointedAt = true }
    override func mouseExited(with event: NSEvent) { isPointedAt = false }

    private var words: NSAttributedString? {
        guard let sentence else { return nil }
        let style = NSMutableParagraphStyle(), font = PageLook.font((16 * scale).rounded())
        style.lineSpacing = 4
        let all = NSMutableAttributedString()
        for (index, piece) in sentence.pieces.enumerated() {
            switch piece {
            case .words(let words): all.append(NSAttributedString(string: words, attributes: [.foregroundColor: RowLook.quiet]))
            case .raised(let words): all.append(NSAttributedString(string: words, attributes: [.foregroundColor: NSColor.labelColor]))
            case .gap:
                // A full stop or a bracket beside it stays on its line.
                func joins(_ piece: Int, _ side: (String) -> Character?) -> Bool {
                    guard sentence.pieces.indices.contains(piece), case .words(let words) = sentence.pieces[piece] else { return false }
                    return side(words).map { !$0.isWhitespace } ?? false
                }
                if joins(index - 1, \.last) { all.append(NSAttributedString(string: "\u{2060}")) }
                all.append(NSAttributedString(attachment: Self.gap(font)))
                if joins(index + 1, \.first) { all.append(NSAttributedString(string: "\u{2060}")) }
            }
        }
        all.addAttributes([.font: font, .paragraphStyle: style], range: NSRange(location: 0, length: all.length))
        return all
    }

    /// As a hole looks on the page, and empty: a word or two are missing.
    private static func gap(_ font: NSFont) -> NSTextAttachment {
        let size = NSSize(width: (font.pointSize * 3).rounded(), height: (font.ascender - font.descender).rounded(.up)), gap = NSTextAttachment()
        let radius = max(3, (font.pointSize / 5).rounded()), tint = HoleLook.tint
        gap.image = NSImage(size: size, flipped: false) { @Sendable room in
            tint.setFill()
            NSBezierPath(roundedRect: room, xRadius: radius, yRadius: radius).fill()
            return true
        }
        gap.bounds = NSRect(origin: NSPoint(x: 0, y: font.descender.rounded(.down)), size: size)
        return gap
    }

    private var line: NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return NSAttributedString(string: name, attributes: [.font: NSFont.systemFont(ofSize: (12 * scale).rounded()), .foregroundColor: RowLook.quiet, .paragraphStyle: style])
    }

    private static let drawing: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine]

    private func high(_ words: NSAttributedString, _ width: CGFloat) -> CGFloat {
        let one = NSLayoutManager().defaultLineHeight(for: PageLook.font((16 * scale).rounded())) + 4
        return min(words.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading]).height, one * CGFloat(Self.lines)).rounded(.up)
    }

    /// - Parameter width: of the words, without the ground around them.
    func height(for width: CGFloat) -> CGFloat { max(16 + (words.map { high($0, width) + 5 } ?? 0) + line.size().height.rounded(.up), 32) }

    private var shape: NSBezierPath { NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10) }
    override func drawFocusRingMask() { shape.fill() }
    override var focusRingMaskBounds: NSRect { bounds }

    override func draw(_ dirty: NSRect) {
        if isHighlighted || isPointedAt {
            (isHighlighted ? NSColor.tertiarySystemFill : .quaternarySystemFill).setFill()
            shape.fill()
        }
        let room = bounds.insetBy(dx: Self.edge, dy: 8), foot = line.size().height.rounded(.up)
        if let words { words.draw(with: NSRect(x: room.minX, y: room.minY, width: room.width, height: room.height - foot - 5), options: Self.drawing) }
        line.draw(with: NSRect(x: room.minX, y: room.maxY - foot, width: room.width, height: foot), options: Self.drawing)
    }
}

/// Words to press, without a frame until the pointer is on them.
final class QuietButton: NSButton {
    static let height: CGFloat = 32, edge: CGFloat = 10
    var onPress: () -> Void = {}
    private let icon: String?
    private var isPointedAt = false { didSet { if isPointedAt != oldValue { needsDisplay = true } } }

    var words: String { didSet { if words != oldValue { setAccessibilityLabel(words); invalidateIntrinsicContentSize(); needsDisplay = true } } }

    init(_ words: String, icon: String? = nil) {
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
    required init?(coder: NSCoder) { nil }

    @objc private func press() { onPress() }
    override var isFlipped: Bool { true }
    override func mouseEntered(with event: NSEvent) { isPointedAt = true }
    override func mouseExited(with event: NSEvent) { isPointedAt = false }

    private var text: NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return NSAttributedString(string: words, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: isPointedAt ? NSColor.labelColor : RowLook.quiet, .paragraphStyle: style])
    }
    private var lead: CGFloat { icon == nil ? 0 : 17 }
    override var intrinsicContentSize: NSSize { NSSize(width: text.size().width.rounded(.up) + 1 + lead + 2 * Self.edge, height: Self.height) }
    override var fittingSize: NSSize { intrinsicContentSize }

    private var shape: NSBezierPath { NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8) }
    override func drawFocusRingMask() { shape.fill() }
    override var focusRingMaskBounds: NSRect { bounds }

    override func draw(_ dirty: NSRect) {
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
        text.draw(with: NSRect(x: Self.edge + lead, y: (bounds.midY - high / 2).rounded(), width: bounds.width - 2 * Self.edge - lead, height: high), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}
