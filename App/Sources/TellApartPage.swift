import AppKit
import ProjectEditor
import ProjectModel
import StoryCards
import StoryMemory

/// Which of several with one name is meant where, in the place of the card. Everything is filled in as far as the book shows it,
/// so the author only corrects what is wrong: a whole chapter at once, or one place, which the others nearby follow.
/// Nothing is kept before they press the button.
final class TellApartPage: NSViewController {
    var onBack: () -> Void = {}
    var onGo: (StoryCard.Place, _ isDone: Bool) -> Void = { _, _ in }
    var onSay: (_ person: Int, _ places: [Int]) -> Void = { _, _ in }
    var onTurn: (SectionID) -> Void = { _ in }
    var onKeep: () -> Void = {}
    var textSize = PageLook.usualSize { didSet { if textSize != oldValue { list.refill() } } }

    let list = SteadyList<NamesakeList.Row>("Places", height: 48)
    private(set) var shown: NamesakeList?
    let keep = NSButton(title: "Keep apart", target: nil, action: nil)
    private let back = FooterButton(), heading = PanelHeading("", .title3, lines: 3), edge = NSBox()
    private let explanation = NSTextField(wrappingLabelWithString: ""), remark = NSTextField(wrappingLabelWithString: "")

    override func loadView() {
        back.image = NSImage(systemSymbolName: "chevron.backward", accessibilityDescription: nil)
        back.imagePosition = .imageLeading
        back.imageHugsTitle = true
        back.contentTintColor = RowLook.quiet
        back.target = self
        back.action = #selector(goBack)
        back.toolTip = "Back to the card without keeping anything  esc"
        keep.target = self
        keep.action = #selector(keepApart)
        keep.keyEquivalent = "\r"
        keep.keyEquivalentModifierMask = .command
        keep.toolTip = "⌘↩"
        keep.setAccessibilityIdentifier("KeepApart")
        edge.boxType = .separator
        for label in [explanation, remark] {
            label.font = .preferredFont(forTextStyle: .subheadline)
            label.textColor = RowLook.quiet
            label.isSelectable = false
            label.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        }
        list.name = { if case .chapter(let one) = $0 { one.title } else { nil } }
        list.cell = { [weak self] row, old in self?.cell(row, old) ?? NSView() }
        list.onGo = { [weak self] row, isDone in self?.go(row, isDone) }
        list.menuItems = { [weak self] row in self?.menu(for: row) ?? [] }
        list.table.onEscape = { [weak self] in self?.onBack() }
        list.table.onDigit = { [weak self] digit in self?.say(digit) ?? false }
        list.table.setAccessibilityIdentifier("TellApart")

        view = NSView()
        let foot = NSStackView(views: [remark, keep])
        foot.orientation = .vertical
        foot.alignment = .leading
        foot.spacing = 8
        foot.detachesHiddenViews = true
        for part in [back, heading, explanation, list.scroll, edge, foot] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        let margin = PanelHeading.margin
        NSLayoutConstraint.activate([
            back.topAnchor.constraint(equalTo: view.topAnchor, constant: 6),
            back.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin - FooterButton.padding),
            back.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: FooterButton.padding - margin),
            heading.topAnchor.constraint(equalTo: back.bottomAnchor, constant: 6),
            heading.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            heading.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -margin),
            explanation.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 2),
            explanation.leadingAnchor.constraint(equalTo: heading.leadingAnchor), explanation.trailingAnchor.constraint(equalTo: heading.trailingAnchor),
            list.scroll.topAnchor.constraint(equalTo: explanation.bottomAnchor, constant: 8),
            list.scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor), list.scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            list.scroll.bottomAnchor.constraint(equalTo: edge.topAnchor),
            edge.leadingAnchor.constraint(equalTo: view.leadingAnchor), edge.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            edge.bottomAnchor.constraint(equalTo: foot.topAnchor, constant: -12),
            foot.leadingAnchor.constraint(equalTo: heading.leadingAnchor), foot.trailingAnchor.constraint(equalTo: heading.trailingAnchor),
            foot.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -14),
        ])
    }

    /// - Parameter card: the name of the card it came from.
    func show(_ new: NamesakeList, from card: String, isAnother: Bool) {
        loadViewIfNeeded()
        shown = new
        back.show(card)
        back.setAccessibilityLabel("Back to the card of \(card) without keeping anything")
        heading.call(new.title)
        explanation.stringValue = new.explanation
        remark.stringValue = new.remark
        remark.isHidden = new.remark.isEmpty
        keep.isEnabled = new.canKeep
        list.show(new.rows, isAnother: isAnother)
    }

    func focus() { if !list.focus() { view.window?.makeFirstResponder(back) } }

    /// The words of a place are others by now.
    func sayWordsChanged() {
        remark.stringValue = "Some of these words were just changed. They are being read again."
        remark.isHidden = false
        NSAccessibility.post(element: remark, notification: .layoutChanged)
    }

    // MARK: Rows

    private func go(_ row: NamesakeList.Row, _ isDone: Bool) {
        switch row {
        case .chapter(let chapter): if isDone { onTurn(chapter.section) }
        case .place(let place): onGo(place.place, isDone)
        }
    }

    private func cell(_ row: NamesakeList.Row, _ old: NSView?) -> NSView {
        switch row {
        case .chapter(let chapter):
            let cell = old as? NamesakeChapterCell ?? NamesakeChapterCell()
            cell.show(chapter, called: words(chapter.who), choices: { [weak self] in self?.choices(chapter.who, chapter.places) ?? [] }) { [weak self] in self?.go(row, true) }
            return cell
        case .place(let place):
            let cell = old as? NamesakePlaceCell ?? NamesakePlaceCell()
            cell.show(place, called: words(place.who), textSize, choices: { [weak self] in self?.choices(place.who, [place.number]) ?? [] }) { [weak self] in self?.go(row, true) }
            return cell
        }
    }

    private func words(_ who: NamesakeList.Who) -> String {
        switch who {
        case .one(let person): shown?.names[person] ?? ""
        case .several(let count): shown?.names.count == 2 ? "Both" : "\(count) of them"
        case .unclear: "Not clear"
        }
    }

    private func choices(_ who: NamesakeList.Who, _ places: [Int]) -> [NSMenuItem] {
        guard let shown else { return [] }
        // One more is always possible. Families use a name again and again.
        return (shown.names + [shown.another]).enumerated().map { person, name in
            let item = NSMenuItem.doing(name, isChosen: who == .one(person)) { [weak self] in self?.onSay(person, places) }
            if person < 9 { (item.keyEquivalent, item.keyEquivalentModifierMask) = ("\(person + 1)", []) }
            return item
        }
    }

    private func menu(for row: NamesakeList.Row) -> [NSMenuItem] {
        switch row {
        case .chapter(let chapter): choices(chapter.who, chapter.places)
        case .place(let place): choices(place.who, [place.number]) + [.separator(), .doing("Go to these words") { [weak self] in self?.onGo(place.place, true) }]
        }
    }

    /// The number of a person, as it stands in the menus, for the chosen row.
    private func say(_ digit: Int) -> Bool {
        guard let row = list.chosen, let names = shown?.names, (1...names.count + 1).contains(digit) else { return false }
        switch row {
        case .chapter(let chapter): onSay(digit - 1, chapter.places)
        case .place(let place): onSay(digit - 1, [place.number])
        }
        return true
    }

    @objc private func goBack() { onBack() }
    @objc private func keepApart() { onKeep() }
    override func cancelOperation(_ sender: Any?) { onBack() }
}

/// Whom a place or a chapter means, with a menu to say otherwise. What is only guessed is quieter than what was said.
private final class WhoButton: FooterButton {
    var choices: () -> [NSMenuItem] = { [] }

    init() {
        super.init(height: 24)
        image = NSImage(systemSymbolName: "chevron.up.chevron.down", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 9, weight: .medium))
        imagePosition = .imageTrailing
        imageHugsTitle = true
        target = self
        action = #selector(open)
        setAccessibilityRole(.popUpButton)
        setContentHuggingPriority(.required, for: .horizontal)
        // "Tom, from Chapter 12" may be longer than there is room for.
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        cell?.lineBreakMode = .byTruncatingTail
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    @objc private func open() {
        let menu = NSMenu()
        menu.items = choices()
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: isFlipped ? bounds.maxY + 4 : -4), in: self)
    }
}

private final class NamesakeChapterCell: NSTableCellView, ListCell {
    private let title = RowWords(wrappingLabelWithString: ""), line = NSTextField(labelWithString: ""), who = WhoButton(), arrow = NSImageView()
    private var place = RowLook.Place.list, called = ""

    init() {
        super.init(frame: .zero)
        title.font = .systemFont(ofSize: NSFont.preferredFont(forTextStyle: .body).pointSize, weight: .medium)
        title.maximumNumberOfLines = 4
        title.cell?.truncatesLastVisibleLine = true
        line.font = .preferredFont(forTextStyle: .subheadline)
        line.isSpoken = false
        arrow.symbolConfiguration = .init(pointSize: 10, weight: .semibold)
        arrow.isSpoken = false
        for label in [title, line] {
            label.isSelectable = false
            label.setContentCompressionResistancePriority(.init(1), for: .horizontal)
            label.setContentHuggingPriority(.init(1), for: .horizontal)
        }
        for part in [arrow, title, line, who] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        let margin = PanelHeading.margin - 6
        NSLayoutConstraint.activate([
            arrow.leadingAnchor.constraint(equalTo: leadingAnchor, constant: margin), arrow.widthAnchor.constraint(equalToConstant: 12),
            arrow.centerYAnchor.constraint(equalTo: title.firstBaselineAnchor, constant: -4),
            title.topAnchor.constraint(equalTo: topAnchor, constant: 7), title.leadingAnchor.constraint(equalTo: arrow.trailingAnchor, constant: 4),
            title.trailingAnchor.constraint(equalTo: who.leadingAnchor, constant: -6),
            line.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2), line.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: title.trailingAnchor), line.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -7),
            who.trailingAnchor.constraint(equalTo: trailingAnchor, constant: FooterButton.padding - margin),
            who.centerYAnchor.constraint(equalTo: title.firstBaselineAnchor, constant: -4),
            who.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.45),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ chapter: NamesakeList.Chapter, called: String, choices: @escaping () -> [NSMenuItem], onPress: @escaping () -> Void) {
        self.called = called
        title.stringValue = chapter.title
        line.stringValue = chapter.line
        arrow.image = NSImage(systemSymbolName: chapter.isOpen ? "chevron.down" : "chevron.forward", accessibilityDescription: nil)
        title.onPress = {
            onPress()
            return true
        }
        title.setAccessibilityLabel("\(chapter.title), \(chapter.line), \(called), \(chapter.isOpen ? "open" : "closed")")
        who.choices = choices
        who.setAccessibilityLabel("Who is meant in \(chapter.title): \(called)")
        who.toolTip = called
        dress(place, isInHand: false)
    }

    func dress(_ place: RowLook.Place, isInHand: Bool) {
        self.place = place
        let strong = RowLook(.title, place, in: effectiveAppearance).words, quiet = RowLook(.scene, place, in: effectiveAppearance).words
        title.textColor = strong
        (line.textColor, arrow.contentTintColor, who.contentTintColor) = (quiet, quiet, quiet)
        who.show(called, color: strong)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        dress(place, isInHand: false)
    }
}

private final class NamesakePlaceCell: NSTableCellView, ListCell {
    private let words = RowWords(wrappingLabelWithString: ""), who = WhoButton(), note = NSTextField(labelWithString: "You said so")
    private var place = RowLook.Place.list, shown: (row: NamesakeList.Place, called: String, size: CGFloat)?

    init() {
        super.init(frame: .zero)
        words.maximumNumberOfLines = 4
        words.isSelectable = false
        words.cell?.truncatesLastVisibleLine = true
        words.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        note.font = .preferredFont(forTextStyle: .subheadline)
        note.isSpoken = false
        for part in [words, who, note] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        let margin = PanelHeading.margin - 6
        NSLayoutConstraint.activate([
            // Below the name of the chapter.
            words.topAnchor.constraint(equalTo: topAnchor, constant: 6), words.leadingAnchor.constraint(equalTo: leadingAnchor, constant: margin + 16),
            words.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -margin),
            who.topAnchor.constraint(equalTo: words.bottomAnchor, constant: 1), who.leadingAnchor.constraint(equalTo: words.leadingAnchor, constant: -FooterButton.padding),
            who.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            note.leadingAnchor.constraint(equalTo: who.trailingAnchor, constant: 4), note.centerYAnchor.constraint(equalTo: who.centerYAnchor),
            note.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -margin),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ row: NamesakeList.Place, called: String, _ textSize: CGFloat, choices: @escaping () -> [NSMenuItem], onPress: @escaping () -> Void) {
        shown = (row, called, textSize)
        note.isHidden = !row.isSaid
        words.onPress = {
            onPress()
            return true
        }
        let sentence = row.sentence.before + row.sentence.words + row.sentence.after
        words.toolTip = sentence
        words.setAccessibilityLabel([sentence, called, row.isSaid ? "You said so" : ""].filter { !$0.isEmpty }.joined(separator: ", "))
        words.spokenActions = {
            NSAccessibilityCustomAction.doing(choices())
        }
        who.choices = choices
        who.setAccessibilityLabel("Who is meant: \(called)")
        dress(place, isInHand: false)
    }

    func dress(_ place: RowLook.Place, isInHand: Bool) {
        self.place = place
        guard let shown else { return }
        let strong = RowLook(.title, place, in: effectiveAppearance).words, quiet = RowLook(.scene, place, in: effectiveAppearance).words
        let size = max(14, (shown.size * 0.82).rounded()), text = NSMutableAttributedString()
        for (part, isMarked) in [(shown.row.sentence.before, false), (shown.row.sentence.words, true), (shown.row.sentence.after, false)] {
            var look: [NSAttributedString.Key: Any] = [
                .font: PageLook.font(size, weight: isMarked ? .semibold : .regular), .foregroundColor: shown.row.place.isBeingReadAgain ? quiet : strong,
            ]
            // Not a matter of weight alone.
            if isMarked { look[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            text.append(NSAttributedString(string: part, attributes: look))
        }
        words.attributedStringValue = text
        note.textColor = quiet
        who.contentTintColor = quiet
        who.show(shown.called, color: shown.row.isSaid ? strong : quiet)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        dress(place, isInHand: false)
    }
}

extension NSAccessibilityCustomAction {
    /// What a menu offers, for VoiceOver.
    static func doing(_ items: [NSMenuItem]) -> [NSAccessibilityCustomAction] {
        items.compactMap { item in
            item.action.map { action in NSAccessibilityCustomAction(name: item.title) { NSApp.sendAction(action, to: item.target, from: item) } }
        }
    }
}
