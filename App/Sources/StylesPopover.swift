import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

/// The text styles behind the Aa button, for everyone who does not know the signs or the shortcuts. Its rows are the
/// items of the Format menu, each looking the way it does on the page.
final class StylesController: NSObject, NSPopoverDelegate {
    private let session: ProjectSession
    private let popover = NSPopover()
    private let list = StylesList()
    private var editor: SectionEditor?

    init(_ session: ProjectSession) {
        self.session = session
        super.init()
        let holder = NSViewController()
        holder.view = list
        popover.contentViewController = holder
        // A click anywhere else puts it away.
        popover.behavior = .transient
        popover.delegate = self
        list.onChoose = { [weak self] item, isLast in self?.choose(item, closes: isLast) }
        list.onCancel = { [weak self] in self?.popover.performClose(nil) }
        // A shortcut works while this is open, and undo does too.
        session.observe(self) { [weak self] _ in self?.update() }
    }

    func toggle(from item: NSToolbarItem, for editor: SectionEditor) {
        if popover.isShown { return popover.performClose(nil) }
        editor.finishTyping()
        self.editor = editor
        list.show(
            WritingMenu.letterStyles(), WritingMenu.elements(of: ProjectForm.named(session.project.form)),
            in: session.project.language(of: editor.section)
        )
        update()
        popover.contentSize = list.fittingSize
        popover.show(relativeTo: item)
        list.window?.makeKey()
        list.focusCurrent()
    }

    private func choose(_ item: NSMenuItem, closes: Bool) {
        editor?.choose(item)
        update()
        guard closes else { return }
        popover.performClose(nil)
        // Back to the same words, wherever the keyboard was before.
        editor?.focus()
    }

    private func update() {
        guard let editor else { return }
        list.update { editor.update($0) }
    }

    func popoverDidClose(_ notification: Notification) { editor = nil }
}

/// Bold and italic side by side, and the styles of a paragraph below them.
private final class StylesList: NSView {
    /// The item, and whether that was all the author came for. Bold and italic are often wanted together.
    var onChoose: (NSMenuItem, Bool) -> Void = { _, _ in }
    var onCancel: () -> Void = {}

    private var letters: [LetterButton] = []
    private var rows: [StyleRow] = []

    func show(_ letterItems: [NSMenuItem], _ elements: [NSMenuItem], in language: LanguageTag) {
        subviews.forEach { $0.removeFromSuperview() }
        let look = PageLook(size: 15)
        letters = letterItems.map(LetterButton.init)
        rows = elements.compactMap { item in
            (item.representedObject as? ProjectForm.TextElement).map { StyleRow(item, look.sample(of: $0, in: language)) }
        }
        for (button, item) in zip(letters, letterItems) { button.onPress = { [weak self] in self?.onChoose(item, false) } }
        for (row, item) in zip(rows, elements) { row.onPress = { [weak self] in self?.onChoose(item, true) } }

        let top = NSStackView(views: letters)
        top.distribution = .fillEqually
        top.spacing = 6
        let line = NSBox()
        line.boxType = .separator
        let styles = NSStackView(views: rows)
        styles.orientation = .vertical
        styles.spacing = 0
        // One group, so that VoiceOver can say which of how many a style is.
        styles.setAccessibilityElement(true)
        styles.setAccessibilityRole(.radioGroup)
        styles.setAccessibilityLabel("Text styles")
        let all = NSStackView(views: [top, line, styles])
        all.orientation = .vertical
        all.spacing = 8
        all.edgeInsets = NSEdgeInsets(top: 12, left: 8, bottom: 8, right: 8)
        all.translatesAutoresizingMaskIntoConstraints = false
        addSubview(all)
        NSLayoutConstraint.activate([
            all.topAnchor.constraint(equalTo: topAnchor), all.bottomAnchor.constraint(equalTo: bottomAnchor),
            all.leadingAnchor.constraint(equalTo: leadingAnchor), all.trailingAnchor.constraint(equalTo: trailingAnchor),
            widthAnchor.constraint(equalToConstant: 260),
            top.widthAnchor.constraint(equalTo: all.widthAnchor, constant: -24),
            line.widthAnchor.constraint(equalTo: top.widthAnchor),
            styles.widthAnchor.constraint(equalTo: all.widthAnchor, constant: -16),
        ] + rows.map { $0.widthAnchor.constraint(equalTo: styles.widthAnchor) })
    }

    func update(_ state: (NSMenuItem) -> Bool) {
        for button in letters { button.show(isEnabled: state(button.item)) }
        for row in rows { row.show(isEnabled: state(row.item)) }
    }

    /// The keyboard starts at the style the author is in.
    func focusCurrent() {
        window?.makeFirstResponder(rows.first { $0.item.state == .on } ?? rows.first)
    }

    override func cancelOperation(_ sender: Any?) { onCancel() }

    /// The arrows go through everything, from top to bottom and side to side.
    override func keyDown(with event: NSEvent) {
        let focused = window?.firstResponder
        let row = rows.firstIndex { $0 === focused }, letter = letters.firstIndex { $0 === focused }
        var next: NSView?
        switch event.specialKey {
        case .downArrow: next = row.map { $0 + 1 < rows.count ? rows[$0 + 1] : rows[$0] } ?? rows.first
        case .upArrow: next = row.map { $0 > 0 ? rows[$0 - 1] : letters.first } ?? letters.first
        case .leftArrow where letter != nil, .rightArrow where letter != nil:
            next = letters[event.specialKey == .leftArrow ? 0 : letters.count - 1]
        default:
            if event.charactersIgnoringModifiers == "\u{1B}" { return onCancel() }
            return super.keyDown(with: event)
        }
        if let next { window?.makeFirstResponder(next) }
    }
}

/// What both kinds of buttons share: they can be reached with the keyboard, and answer to the pointer at once.
private class StyleButton: NSButton {
    let item: NSMenuItem
    var onPress: () -> Void = {}
    private(set) var isPointedAt = false { didSet { if isPointedAt != oldValue { needsDisplay = true } } }

    init(_ item: NSMenuItem) {
        self.item = item
        super.init(frame: .zero)
        title = item.title
        isBordered = false
        focusRingType = .default
        target = self
        action = #selector(pressed)
        toolTip = MainMenu.tip(item)
        setAccessibilityLabel(item.title)
        translatesAutoresizingMaskIntoConstraints = false
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    @objc private func pressed() { onPress() }

    func show(isEnabled: Bool) {
        self.isEnabled = isEnabled
        setAccessibilityValue(item.state == .on ? 1 : item.state == .mixed ? 2 : 0)
        needsDisplay = true
    }

    override var acceptsFirstResponder: Bool { isEnabled }
    override var canBecomeKeyView: Bool { isEnabled }
    override func mouseEntered(with event: NSEvent) { isPointedAt = true }
    override func mouseExited(with event: NSEvent) { isPointedAt = false }

    override func keyDown(with event: NSEvent) {
        switch event.charactersIgnoringModifiers {
        case "\r", "\u{3}", " ": performClick(nil)
        default: nextResponder?.keyDown(with: event)
        }
    }

    static let radius: CGFloat = 6
    var shape: NSBezierPath { NSBezierPath(roundedRect: bounds, xRadius: Self.radius, yRadius: Self.radius) }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { shape.fill() }

    func fill(_ isOn: Bool) {
        let color: NSColor? = isHighlighted ? .tertiarySystemFill : isOn ? .secondarySystemFill : isPointedAt && isEnabled ? .quaternarySystemFill : nil
        color?.setFill()
        if color != nil { shape.fill() }
        if isOn, effectiveAppearance.isHighContrast {
            NSColor.labelColor.setStroke()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: Self.radius, yRadius: Self.radius).stroke()
        }
    }

    /// A symbol in the middle of a rectangle.
    func draw(_ symbol: String, _ size: CGFloat, in rect: NSRect, _ color: NSColor) {
        let look = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold).applying(.init(paletteColors: [color]))
        guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(look) else { return }
        let origin = NSPoint(x: rect.midX - image.size.width / 2, y: rect.midY - image.size.height / 2)
        image.draw(in: NSRect(origin: origin, size: image.size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    var ink: NSColor { isEnabled ? .labelColor : .disabledControlTextColor }
}

private final class LetterButton: StyleButton {
    override init(_ item: NSMenuItem) {
        super.init(item)
        setButtonType(.pushOnPushOff)
        heightAnchor.constraint(equalToConstant: 30).isActive = true
    }

    override func draw(_ dirtyRect: NSRect) {
        fill(item.state != .off)
        draw(item.title.lowercased(), 14, in: bounds, ink)
    }
}

private final class StyleRow: StyleButton {
    private let sample: PageLook.Sample

    init(_ item: NSMenuItem, _ sample: PageLook.Sample) {
        self.sample = sample
        super.init(item)
        setAccessibilityRole(.radioButton)
        heightAnchor.constraint(equalToConstant: max(30, (sample.text.size().height + 10).rounded(.up))).isActive = true
    }

    override func draw(_ dirtyRect: NSRect) {
        fill(false)
        // The mark, as in a menu: a tick for the style of everything chosen, a dash for a part of it.
        if item.state != .off {
            draw(item.state == .on ? "checkmark" : "minus", 11, in: NSRect(x: 4, y: 0, width: 20, height: bounds.height), ink)
        }
        let start = 28 + sample.indent
        let shortcut = NSAttributedString(string: MainMenu.shortcut(of: item), attributes: [
            .font: NSFont.systemFont(ofSize: 12), .foregroundColor: isEnabled ? NSColor.secondaryLabelColor : ink,
        ])
        let room = shortcut.size(), end = bounds.width - 8 - room.width
        shortcut.draw(at: NSPoint(x: end, y: ((bounds.height - room.height) / 2).rounded()))
        let text = NSMutableAttributedString(attributedString: sample.text), all = NSRange(location: 0, length: text.length)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        text.addAttributes([.foregroundColor: ink, .paragraphStyle: style], range: all)
        let height = text.size().height
        text.draw(in: NSRect(x: start, y: ((bounds.height - height) / 2).rounded(), width: max(0, end - 8 - start), height: height))
        if sample.hasEdge {
            NSColor.tertiaryLabelColor.setFill()
            NSBezierPath(roundedRect: NSRect(x: 28, y: 6, width: 2, height: bounds.height - 12), xRadius: 1, yRadius: 1).fill()
        }
    }
}
