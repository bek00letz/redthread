import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

/// The text styles, for everyone who does not know the signs or the shortcuts. Its rows are items of the menus, each
/// looking the way it does on the page. The Aa button opens it, and so does a command, at the cursor. It never opens
/// by itself.
final class StylesController: NSObject {
    enum Origin {
        case button(NSToolbarItem)
        /// Beside the selection, if there is one.
        case cursor
    }

    private let session: ProjectSession
    private let panel = SmallPanel()
    private var list: StylesList?
    private var editor: SectionEditor?

    init(_ session: ProjectSession) {
        self.session = session
        super.init()
        panel.onClose = { [weak self] in
            self?.editor?.onNextMarks = {}
            self?.editor = nil
            self?.list = nil
        }
        session.observe(self) { [weak self] _ in self?.update() }
    }

    func toggle(_ origin: Origin, for editor: SectionEditor) {
        if panel.isOpen { return panel.close() }
        if case .button = origin, panel.wasClosedByThisClick { return }
        editor.finishTyping()
        let list = StylesList()
        list.onChoose = { [weak self] item, isLast in self?.choose(item, closes: isLast) }
        list.onCancel = { [weak self] in self?.panel.close() }
        // A shortcut works while this is open, and undo does too: whatever would take it on the page takes it now.
        list.findTaker = { [weak self] in self?.editor?.taker(of: $0) }
        self.list = list
        self.editor = editor
        editor.onNextMarks = { [weak self] in self?.update() }
        let form = ProjectForm.named(session.project.form)
        // Beside Aa there is a button for a new scene already.
        let isAtCursor = if case .cursor = origin { true } else { false }
        list.show(
            WritingMenu.letterStyles(), WritingMenu.elements(editor.elements, of: form),
            (isAtCursor && form.usesScenes ? [(WritingMenu.newScene(), WritingMenu.sceneSymbol)] : [])
                + (WordingBeside.item(for: editor).map { [($0, WordingBeside.symbol)] } ?? []),
            in: session.project.language(of: editor.section), form.id
        )
        update()
        let holder = NSViewController()
        holder.view = list
        switch origin {
        case .button(let item): panel.open(holder, size: list.fittingSize, .below(item))
        case .cursor:
            let place = editor.showSelection()
            // Below the words, or above them where there is no room.
            panel.open(holder, size: list.fittingSize, .beside(place.rect, of: place.area, .maxY))
        }
        list.window?.makeKey()
        list.focusCurrent()
    }

    private func choose(_ item: NSMenuItem, closes: Bool) {
        let editor = editor, window = editor?.view.window, before = window?.firstResponder
        editor?.choose(item)
        update()
        guard closes else { return }
        panel.close()
        // Back to the same words, wherever the keyboard was before, unless the command led it somewhere.
        if window?.firstResponder === before || window?.firstResponder === window { editor?.focus() }
    }

    private func update() {
        guard let editor else { return }
        list?.update { editor.update($0) }
    }
}

/// Bold and italic side by side, and the styles of a paragraph below them.
private final class StylesList: NSView {
    /// The item, and whether that was all the author came for. Bold and italic are often wanted together.
    var onChoose: (NSMenuItem, Bool) -> Void = { _, _ in }
    var onCancel: () -> Void = {}
    /// Who takes a command of the menus.
    var findTaker: (Selector) -> NSResponder? = { _ in nil }

    private var letters: [LetterButton] = []
    private var styles: [StyleRow] = []
    private var commands: [CommandRow] = []
    /// Everything below bold and italic, from top to bottom.
    private var rows: [StyleButton] { styles + commands }

    /// - Parameter others: commands that are not styles, below them.
    func show(_ letterItems: [NSMenuItem], _ elements: [NSMenuItem], _ others: [(item: NSMenuItem, symbol: String)], in language: LanguageTag, _ form: FormID) {
        subviews.forEach { $0.removeFromSuperview() }
        let look = PageLook(size: 15, form: form)
        letters = letterItems.map(LetterButton.init)
        commands = others.map { CommandRow($0.item, $0.symbol) }
        styles = elements.compactMap { item in
            (item.representedObject as? ProjectForm.TextElement).map { StyleRow(item, look.sample(of: $0, in: language)) }
        }
        for button in letters { button.onPress = { [weak self, item = button.item] in self?.onChoose(item, false) } }
        for row in rows { row.onPress = { [weak self, item = row.item] in self?.onChoose(item, true) } }

        let top = NSStackView(views: letters)
        top.distribution = .fillEqually
        top.spacing = 6
        func list(_ rows: [NSView]) -> NSStackView {
            let list = NSStackView(views: rows)
            list.orientation = .vertical
            list.spacing = 0
            return list
        }
        let group = list(styles)
        // One group, so that VoiceOver can say which of how many a style is.
        group.setAccessibilityElement(true)
        group.setAccessibilityRole(.radioGroup)
        group.setAccessibilityLabel("Text styles")
        let lists = commands.isEmpty ? [group] : [group, list(commands)]
        let lines = lists.map { _ in
            let line = NSBox()
            line.boxType = .separator
            return line
        }
        let all = NSStackView(views: [top as NSView] + zip(lines, lists).flatMap { [$0 as NSView, $1] })
        all.orientation = .vertical
        all.spacing = 8
        all.edgeInsets = NSEdgeInsets(top: 12, left: 8, bottom: 8, right: 8)
        all.translatesAutoresizingMaskIntoConstraints = false
        addSubview(all)
        NSLayoutConstraint.activate([
            all.topAnchor.constraint(equalTo: topAnchor), all.bottomAnchor.constraint(equalTo: bottomAnchor),
            all.leadingAnchor.constraint(equalTo: leadingAnchor), all.trailingAnchor.constraint(equalTo: trailingAnchor),
            all.widthAnchor.constraint(equalToConstant: 260),
        ])
        // The rows reach a little further out than their words, as the selection of a list does.
        for view in [top as NSView] + lines { view.widthAnchor.constraint(equalTo: all.widthAnchor, constant: -24).isActive = true }
        for view in (lists as [NSView]) + (rows as [NSView]) { view.widthAnchor.constraint(equalTo: all.widthAnchor, constant: -16).isActive = true }
    }

    func update(_ state: (NSMenuItem) -> Bool) {
        for button in letters { button.show(isEnabled: state(button.item)) }
        for row in rows { row.show(isEnabled: state(row.item)) }
    }

    /// The keyboard starts at the style the author is in.
    func focusCurrent() {
        window?.makeFirstResponder(styles.first { $0.item.state == .on } ?? styles.first)
    }

    override func cancelOperation(_ sender: Any?) { onCancel() }

    /// A popover has the keyboard to itself. AppKit looks for the taker of a command in the popover and in the window
    /// below, but not on the page, so a shortcut would find nobody.
    override func supplementalTarget(forAction action: Selector, sender: Any?) -> Any? {
        findTaker(action) ?? super.supplementalTarget(forAction: action, sender: sender)
    }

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
        allowsMixedState = true
        state = item.state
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

    /// The shortcut at the right, as in a menu.
    /// - Returns: where it begins.
    func drawShortcut() -> CGFloat {
        let shortcut = NSAttributedString(string: MainMenu.shortcut(of: item), attributes: [
            .font: NSFont.systemFont(ofSize: 12), .foregroundColor: isEnabled ? NSColor.secondaryLabelColor : ink,
        ])
        let room = shortcut.size(), start = bounds.width - 8 - room.width
        shortcut.draw(at: NSPoint(x: start, y: ((bounds.height - room.height) / 2).rounded()))
        return start
    }

    /// One line in the middle of the height.
    func draw(_ words: NSAttributedString, from start: CGFloat, to end: CGFloat) {
        let text = NSMutableAttributedString(attributedString: words), style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        text.addAttributes([.foregroundColor: ink, .paragraphStyle: style], range: NSRange(location: 0, length: text.length))
        let height = text.size().height
        text.draw(in: NSRect(x: start, y: ((bounds.height - height) / 2).rounded(), width: max(0, end - 8 - start), height: height))
    }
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
        draw(sample.text, from: 28 + sample.indent, to: drawShortcut())
        if sample.hasEdge {
            NSColor.tertiaryLabelColor.setFill()
            NSBezierPath(roundedRect: NSRect(x: 28, y: 6, width: 2, height: bounds.height - 12), xRadius: 1, yRadius: 1).fill()
        }
    }
}

/// Something to do at the cursor. In the letters of the app, because it is no style.
private final class CommandRow: StyleButton {
    private let symbol: String

    init(_ item: NSMenuItem, _ symbol: String) {
        self.symbol = symbol
        super.init(item)
        heightAnchor.constraint(equalToConstant: 30).isActive = true
    }

    override func draw(_ dirtyRect: NSRect) {
        fill(false)
        draw(symbol, 11, in: NSRect(x: 4, y: 0, width: 20, height: bounds.height), ink)
        draw(NSAttributedString(string: item.title, attributes: [.font: NSFont.systemFont(ofSize: 13)]), from: 28, to: drawShortcut())
    }
}
