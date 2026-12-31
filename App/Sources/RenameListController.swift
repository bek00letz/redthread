import AppKit
import ProjectEditor
import ProjectSession
import StoryCards

/// Another name for somebody or somewhere, everywhere in the project, in the sidebar's place like everything that is found.
/// Every row shows its sentence as it will be. What only the author can decide comes first and waits for them.
final class RenameListController: NSViewController, KeyboardKeeper {
    var onChange: (RenameDraft) -> Void = { _ in }
    var onGo: (RenameList.Place) -> Void = { _ in }
    var onRename: () -> Void = {}
    var onClose: () -> Void = {}

    private(set) var draft: RenameDraft?
    private(set) var shown: RenameList?
    let list = SteadyList<RenameList.Row>("Places with this name", height: 48)
    private let heading = PanelHeading("", lines: 2), field = NameField(), forms = NSStackView()
    private let nothing = NSTextField(wrappingLabelWithString: ""), remark = NSTextField(wrappingLabelWithString: "")
    let rename = NSButton(title: "Change everywhere", target: nil, action: nil)
    private var formRows: [String: NameField] = [:]
    /// Where the words in the list begin.
    private static let margin: CGFloat = 22

    override func loadView() {
        field.placeholderString = "New name"
        field.setAccessibilityLabel("New name")
        field.setAccessibilityIdentifier("NewName")
        field.onChange = { [weak self] name in self?.change { $0.name = name } }
        field.onClose = { [weak self] in self?.onClose() }
        field.onReturn = { [weak self] in _ = self?.list.focus() }
        forms.orientation = .vertical
        forms.alignment = .width
        forms.spacing = 6
        let head = NSStackView(views: [heading, field, forms])
        head.orientation = .vertical
        head.alignment = .leading
        head.spacing = 8
        head.detachesHiddenViews = true
        head.edgeInsets = NSEdgeInsets(top: 8, left: Self.margin, bottom: 12, right: Self.margin)

        list.cell = { [weak self] row, old in self?.cell(row, old) ?? NSView() }
        list.canChoose = { if case .place = $0 { true } else { false } }
        list.name = { if case .place(let one) = $0 { one.sentence.words } else { nil } }
        list.onGo = { [weak self] row, _ in if case .place(let one) = row { self?.onGo(one) } }
        list.table.onEscape = { [weak self] in self?.onClose() }
        list.table.onAnswer = { [weak self] in self?.answerChosen($0) ?? false }
        list.menuItems = { [weak self] row in self?.menu(for: row) ?? [] }
        list.table.setAccessibilityIdentifier("RenameList")
        list.scroll.setContentHuggingPriority(.init(1), for: .vertical)

        for label in [nothing, remark] {
            label.textColor = RowLook.quiet
            label.isSelectable = false
            label.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        }
        nothing.font = .preferredFont(forTextStyle: .callout)
        nothing.alignment = .center
        remark.font = .preferredFont(forTextStyle: .subheadline)

        let cancel = NSButton(title: "Cancel", target: self, action: #selector(leave))
        rename.target = self
        rename.action = #selector(doRename)
        rename.keyEquivalent = "\r"
        rename.keyEquivalentModifierMask = .command
        rename.toolTip = "⌘↩"
        rename.setAccessibilityIdentifier("RenameEverywhere")
        let space = NSView()
        space.setContentHuggingPriority(.init(1), for: .horizontal)
        let buttons = NSStackView(views: [cancel, space, rename])
        let foot = NSStackView(views: [remark, buttons])
        foot.orientation = .vertical
        foot.alignment = .width
        foot.spacing = 8
        foot.detachesHiddenViews = true
        foot.edgeInsets = NSEdgeInsets(top: 10, left: Self.margin, bottom: 12, right: Self.margin)

        let back = ListBackground()
        back.frame = NSRect(x: 0, y: 0, width: 240, height: 700)
        let edges = (0..<2).map { _ in NSBox() }
        for edge in edges { edge.boxType = .separator }
        let body = NSStackView(views: [head, edges[0], list.scroll, edges[1], foot])
        body.orientation = .vertical
        body.alignment = .width
        body.spacing = 0
        for view in [body, nothing] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            back.addSubview(view)
        }
        NSLayoutConstraint.activate([
            body.topAnchor.constraint(equalTo: back.safeAreaLayoutGuide.topAnchor), body.bottomAnchor.constraint(equalTo: back.bottomAnchor),
            body.leadingAnchor.constraint(equalTo: back.leadingAnchor), body.trailingAnchor.constraint(equalTo: back.trailingAnchor),
            field.widthAnchor.constraint(equalTo: head.widthAnchor, constant: -Self.margin * 2), forms.widthAnchor.constraint(equalTo: field.widthAnchor),
            buttons.widthAnchor.constraint(equalTo: foot.widthAnchor, constant: -Self.margin * 2), head.widthAnchor.constraint(equalTo: body.widthAnchor), foot.widthAnchor.constraint(equalTo: body.widthAnchor),
            heading.widthAnchor.constraint(lessThanOrEqualTo: field.widthAnchor),
            nothing.topAnchor.constraint(equalTo: list.scroll.topAnchor, constant: 32),
            nothing.leadingAnchor.constraint(equalTo: back.leadingAnchor, constant: 20), nothing.trailingAnchor.constraint(equalTo: back.trailingAnchor, constant: -20),
        ])
        view = back
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.group)
    }

    func focus() { view.window?.makeFirstResponder(field) }

    // MARK: Showing

    /// - Parameter remark: something to say in the place of the list's own words beside the button.
    func show(_ new: RenameList, _ draft: RenameDraft, isAnother: Bool, remark words: String? = nil) {
        loadViewIfNeeded()
        (shown, self.draft) = (new, draft)
        heading.call(new.title)
        view.setAccessibilityLabel(new.title)
        field.show(draft.name)
        show(new.forms)
        nothing.stringValue = new.nothing ?? ""
        nothing.isHidden = new.nothing == nil
        remark.stringValue = words ?? new.remark ?? ""
        remark.isHidden = remark.stringValue.isEmpty
        rename.title = new.button
        rename.isEnabled = new.canChange
        list.show(new.rows, isAnother: isAnother)
    }

    /// The other names, each with what becomes of it.
    private func show(_ new: [RenameList.Form]) {
        if Set(new.map(\.old)) != Set(formRows.keys) {
            formRows = [:]
            forms.setViews(new.map { form in
                let old = NSTextField(labelWithString: form.old), arrow = NSImageView(image: NSImage(systemSymbolName: "arrow.forward", accessibilityDescription: nil) ?? NSImage())
                old.font = .preferredFont(forTextStyle: .callout)
                old.lineBreakMode = .byTruncatingTail
                old.toolTip = form.old
                old.setContentCompressionResistancePriority(.init(1), for: .horizontal)
                arrow.symbolConfiguration = .init(textStyle: .subheadline)
                arrow.contentTintColor = RowLook.quiet
                arrow.isSpoken = false
                let field = NameField()
                field.controlSize = .small
                field.font = .preferredFont(forTextStyle: .callout)
                field.placeholderString = "stays"
                field.setAccessibilityLabel("What “\(form.old)” becomes")
                field.onChange = { [weak self] words in self?.change { $0.forms[form.old] = words } }
                field.onClose = { [weak self] in self?.onClose() }
                formRows[form.old] = field
                let row = NSStackView(views: [old, arrow, field])
                row.spacing = 6
                field.widthAnchor.constraint(equalTo: row.widthAnchor, multiplier: 0.5).isActive = true
                old.setContentHuggingPriority(.init(1), for: .horizontal)
                return row
            }, in: .top)
        }
        for form in new { formRows[form.old]?.show(form.new) }
        forms.isHidden = new.isEmpty
    }

    private func cell(_ row: RenameList.Row, _ old: NSView?) -> NSView {
        switch row {
        case .heading(let heading):
            let cell = old as? RenameHeadingCell ?? RenameHeadingCell()
            cell.show(heading) { [weak self] in self?.change { $0.turned.formSymmetricDifference([heading.group]) } }
            return cell
        case .everyone(let one):
            let cell = old as? AskingCell ?? AskingCell()
            cell.ask(one) { [weak self] isEvery in self?.change { $0.everyone[one.form] = isEvery } }
            return cell
        case .taken(let one):
            let cell = old as? AskingCell ?? AskingCell()
            cell.ask(one) { [weak self] isSame in self?.change { $0.isSame[one.name] = isSame } }
            return cell
        case .note(let words):
            let cell = old as? NoteCell ?? NoteCell()
            cell.show(words)
            return cell
        case .chapter(let chapter):
            let cell = old as? FoundChapterCell ?? FoundChapterCell()
            let count = chapter.places.count, isTicked = chapter.group == .sure || chapter.group == .notes
            cell.show(chapter.title, count, !isTicked ? nil : chapter.ticked == count ? .on : chapter.ticked == 0 ? .off : .mixed)
            cell.onTick = { [weak self] in self?.answer(chapter.places, chapter.ticked == count ? .keep : .change) }
            return cell
        case .place(let place) where place.group == .look && place.canChange:
            let cell = old as? AskingCell ?? AskingCell()
            cell.ask(place) { [weak self] answer in self?.answer([place.id], answer) }
            return cell
        case .place(let place):
            let cell = old as? FoundCell ?? FoundCell()
            let below = [place.spot, place.reason].compactMap { $0 }.joined(separator: " · ")
            cell.show(place.sentence, below.isEmpty ? nil : below, isTitle: false, place.canChange ? place.answer == .change ? .on : .off : nil, isAlreadySo: false)
            cell.onTick = { [weak self] in self?.answer([place.id], place.answer == .change ? .keep : .change) }
            return cell
        }
    }

    // MARK: What the author does

    private func change(_ work: (inout RenameDraft) -> Void) {
        guard var draft else { return }
        work(&draft)
        if draft != self.draft { onChange(draft) }
    }

    private func answer(_ places: [RenameList.Place.ID], _ answer: RenameDraft.Answer) { change { for place in places { $0.answers[place] = answer } } }

    /// Y and N answer the row the keyboard is at, and Space turns its answer round.
    private func answerChosen(_ key: KeyTable.Answer) -> Bool {
        guard case .place(let place) = list.chosen, place.canChange else { return false }
        answer([place.id], key == .yes || key == .other && place.answer != .change ? .change : .keep)
        return true
    }

    private func menu(for row: RenameList.Row) -> [NSMenuItem] {
        guard case .place(let place) = row else { return [] }
        let go = NSMenuItem.doing("Go to these words") { [weak self] in self?.onGo(place) }
        if !place.canChange { return [go] }
        return [go, .separator()] + [("Change here", RenameDraft.Answer.change), ("Keep here", .keep)].map { title, answer in
            .doing(title, isChosen: place.answer == answer) { [weak self] in self?.answer([place.id], answer) }
        }
    }

    @objc private func leave() { onClose() }
    @objc private func doRename() { onRename() }
    override func cancelOperation(_ sender: Any?) { onClose() }
}

/// A field for a name.
private final class NameField: NSTextField, NSTextFieldDelegate {
    var onChange: (String) -> Void = { _ in }
    var onReturn: () -> Void = {}
    var onClose: () -> Void = {}

    override class var cellClass: AnyClass? {
        get { NameCell.self }
        set {}
    }

    init() {
        super.init(frame: .zero)
        delegate = self
        isEditable = true
        isBezeled = true
        bezelStyle = .roundedBezel
        cell?.usesSingleLineMode = true
        cell?.isScrollable = true
        setContentCompressionResistancePriority(.init(200), for: .horizontal)
        setContentHuggingPriority(.init(1), for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Never while it is being typed in.
    func show(_ words: String) { if stringValue != words, currentEditor() == nil { stringValue = words } }

    func controlTextDidChange(_ notification: Notification) {
        if (currentEditor() as? NSTextView)?.hasMarkedText() != true { onChange(stringValue) }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertNewline(_:)): onReturn()
        case #selector(NSResponder.cancelOperation(_:)): onClose()
        default: return false
        }
        return true
    }
}

/// A name is typed. Words let go of here on their way from the page to the contents would become one.
private final class NameCell: NSTextFieldCell {
    private final class Editor: NSTextView {
        override var acceptableDragTypes: [NSPasteboard.PasteboardType] { [] }
    }

    private lazy var editor = {
        let editor = Editor()
        editor.isFieldEditor = true
        return editor
    }()

    override func fieldEditor(for view: NSView) -> NSTextView? { editor }
}

/// "To check", "Sure" and the others, which open and close.
private final class RenameHeadingCell: NSTableCellView, ListCell {
    private let button = FooterButton(), count = NSTextField(labelWithString: "")
    private var onTurn: () -> Void = {}

    init() {
        super.init(frame: .zero)
        button.imagePosition = .imageLeading
        button.imageHugsTitle = true
        button.contentTintColor = RowLook.quiet
        button.target = self
        button.action = #selector(turn)
        count.font = SidebarFooter.font
        count.textColor = RowLook.quiet
        count.isSpoken = false
        for part in [button, count] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        NSLayoutConstraint.activate([
            button.topAnchor.constraint(equalTo: topAnchor, constant: 10), button.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            button.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16 - FooterButton.padding),
            count.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16), count.centerYAnchor.constraint(equalTo: button.centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ heading: RenameList.Heading, onTurn: @escaping () -> Void) {
        self.onTurn = onTurn
        button.image = NSImage(systemSymbolName: heading.isOpen ? "chevron.down" : "chevron.forward", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        button.attributedTitle = NSAttributedString(string: heading.title, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.preferredFont(forTextStyle: .body).pointSize, weight: .semibold), .foregroundColor: NSColor.labelColor,
        ])
        button.setAccessibilityLabel("\(heading.title), \(heading.count.formatted()), \(heading.isOpen ? "open" : "closed")")
        count.stringValue = heading.count == 0 ? "" : heading.count.formatted()
    }

    func dress(_ place: RowLook.Place, isInHand: Bool) {}
    @objc private func turn() { onTurn() }
}

private final class NoteCell: NSTableCellView, ListCell {
    private let words = NSTextField(wrappingLabelWithString: "")

    init() {
        super.init(frame: .zero)
        words.font = .preferredFont(forTextStyle: .subheadline)
        words.textColor = RowLook.quiet
        words.isSelectable = false
        words.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        words.translatesAutoresizingMaskIntoConstraints = false
        addSubview(words)
        NSLayoutConstraint.activate([
            words.topAnchor.constraint(equalTo: topAnchor, constant: 6), words.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            words.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), words.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ words: String) { self.words.stringValue = words }
    func dress(_ place: RowLook.Place, isInHand: Bool) {}
}

/// Words that wait for one of two answers. Neither is chosen before the author chose it.
private final class AskingCell: NSTableCellView, ListCell {
    private let words = NSTextField(wrappingLabelWithString: ""), why = NSTextField(wrappingLabelWithString: "")
    private let answers = NSSegmentedControl(labels: ["Change", "Keep"], trackingMode: .selectOne, target: nil, action: nil)
    private var sentence: FoundSentence?, isKept = false
    private var place = RowLook.Place.list
    private var onAnswer: (Int) -> Void = { _ in }

    init() {
        super.init(frame: .zero)
        answers.controlSize = .small
        answers.target = self
        answers.action = #selector(answer)
        words.maximumNumberOfLines = 4
        why.font = .preferredFont(forTextStyle: .subheadline)
        for label in [words, why] {
            label.isSelectable = false
            label.cell?.truncatesLastVisibleLine = true
            label.setContentCompressionResistancePriority(.init(1), for: .horizontal)
            label.setContentHuggingPriority(.init(1), for: .horizontal)
        }
        let texts = NSStackView(views: [words, why])
        texts.orientation = .vertical
        texts.alignment = .width
        texts.spacing = 2
        for part in [texts, answers] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        NSLayoutConstraint.activate([
            texts.topAnchor.constraint(equalTo: topAnchor, constant: 7),
            texts.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), texts.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            answers.topAnchor.constraint(equalTo: texts.bottomAnchor, constant: 7), answers.leadingAnchor.constraint(equalTo: texts.leadingAnchor),
            answers.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func ask(_ place: RenameList.Place, onAnswer: @escaping (RenameDraft.Answer) -> Void) {
        (sentence, isKept) = (place.sentence, place.answer == .keep)
        show(["Change", "Keep"], chosen: place.answer.map { $0 == .change ? 0 : 1 }, [place.spot, place.reason].compactMap { $0 }.joined(separator: " · ")) { onAnswer($0 == 0 ? .change : .keep) }
        words.toolTip = place.sentence.before + place.sentence.words + place.sentence.after
        answers.setAccessibilityLabel(words.toolTip)
        dress()
    }

    func ask(_ one: RenameList.Everyone, onAnswer: @escaping (Bool) -> Void) {
        ask(one.question, ["Yes", "Not always"], chosen: nil, one.places) { onAnswer($0 == 0) }
    }

    func ask(_ one: RenameList.Taken, onAnswer: @escaping (Bool) -> Void) {
        ask(one.question, ["Yes", "No"], chosen: one.answer.map { $0 ? 0 : 1 }, "\(Quoted.name(one.name)) is a name in the book already") { onAnswer($0 == 0) }
    }

    private func ask(_ question: String, _ labels: [String], chosen: Int?, _ below: String, _ onAnswer: @escaping (Int) -> Void) {
        sentence = nil
        words.font = .systemFont(ofSize: NSFont.preferredFont(forTextStyle: .callout).pointSize, weight: .medium)
        words.stringValue = question
        words.toolTip = nil
        show(labels, chosen: chosen, below, onAnswer)
        answers.setAccessibilityLabel(question)
        dress()
    }

    private func show(_ labels: [String], chosen: Int?, _ below: String, _ onAnswer: @escaping (Int) -> Void) {
        for (index, label) in labels.enumerated() {
            answers.setLabel(label, forSegment: index)
            answers.setSelected(index == chosen, forSegment: index)
        }
        why.stringValue = below
        why.isHidden = below.isEmpty
        self.onAnswer = onAnswer
    }

    func dress(_ place: RowLook.Place, isInHand: Bool) {
        guard place != self.place else { return }
        self.place = place
        dress()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        dress()
    }

    private func dress() {
        if let sentence { words.attributedStringValue = sentence.dressed(place, in: effectiveAppearance, isLeftOut: isKept) } else { words.textColor = RowLook(.title, place, in: effectiveAppearance).words }
        why.textColor = RowLook(.scene, place, in: effectiveAppearance).words
    }

    @objc private func answer() { onAnswer(answers.selectedSegment) }
}
