import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession
import WordFiles
import WordOpening

/// Looking a book over: its chapters and scenes on the left, the text of the chosen one beside it, and the list of
/// what didn't come across. It works on a copy, so nothing changes in the book until the author is done.
///
/// The same view before a book is made and later, on a book that is open.
final class LookOverController: NSViewController {
    enum Pane: Int { case rows, report }

    let arrangement: Arrangement
    /// The author is done. What they made of it is in the arrangement.
    var onFinish: () -> Void = {}
    var onLeave: () -> Void = {}
    /// While the book is being made or changed, nothing here may move.
    var isBusy = false { didSet { if isBusy != oldValue { showBusy() } } }

    private let report: WordReport?
    private var pane: Pane
    private let list: LookOverList
    private let text = LookOverText(), words: LookOverReport
    private let summary = NSTextField(labelWithString: "")
    private let panes = NSSegmentedControl()
    private let blankLines = NSButton(checkboxWithTitle: "Blank lines separate scenes", target: nil, action: nil)
    private let titleField = NSTextField(), why = NSTextField(wrappingLabelWithString: "")
    private let buttons = WrappingRow()
    private let rowsView = NSView(), side = Hairline(), detail = NSView(), sign = NSProgressIndicator()
    private var wide: [NSLayoutConstraint] = [], narrow: [NSLayoutConstraint] = []
    private var isNarrow: Bool?
    private var counting: Task<Void, Never>?
    private var showingSign: Task<Void, any Error>?
    private let counter = WordCounter()
    /// The row whose text and title are shown.
    private var shown: Arrangement.Row?
    private var lastIndex = 0

    init(_ arrangement: Arrangement, report: WordReport?, showing pane: Pane = .rows) {
        self.arrangement = arrangement
        self.report = report
        self.pane = report == nil ? .rows : pane
        list = LookOverList(arrangement)
        words = LookOverReport(report ?? WordReport())
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    // MARK: Building

    override func loadView() {
        summary.font = .preferredFont(forTextStyle: .callout)
        summary.textColor = quiet
        summary.lineBreakMode = .byTruncatingTail
        summary.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        summary.setContentHuggingPriority(.init(1), for: .horizontal)
        summary.setAccessibilityIdentifier("LookOverSummary")
        panes.segmentCount = 2
        panes.setLabel("Chapters and scenes", forSegment: 0)
        panes.setLabel("What didn’t come across", forSegment: 1)
        panes.trackingMode = .selectOne
        panes.selectedSegment = pane.rawValue
        panes.target = self
        panes.action = #selector(changePane)
        panes.isHidden = report == nil
        panes.setContentCompressionResistancePriority(.init(740), for: .horizontal)
        panes.setAccessibilityLabel("Show")
        panes.setAccessibilityIdentifier("LookOverPanes")
        blankLines.allowsMixedState = true
        blankLines.target = self
        blankLines.action = #selector(answerBlankLines)
        blankLines.isHidden = !arrangement.asksAboutBlankLines
        blankLines.toolTip = "For every blank line in the file at once"
        sign.style = .spinning
        sign.controlSize = .small
        sign.isHidden = true

        let facts = NSStackView(views: [summary, sign])
        facts.setHuggingPriority(.init(1), for: .horizontal)
        let header = NSStackView(views: [panes, facts, blankLines])
        header.orientation = .vertical
        header.alignment = .leading
        header.spacing = 8
        header.edgeInsets = NSEdgeInsets(top: 12, left: 20, bottom: 12, right: 20)
        let line = NSBox()
        line.boxType = .separator

        list.onChoose = { [weak self] in self?.showChosen(keepsPlace: false) }
        list.onName = { [weak self] in self?.beginNaming() }
        list.onRemove = { [weak self] in
            guard let self else { return }
            let offers = arrangement.offers(for: list.chosen)
            guard let offer = offers.first(where: { [.leaveOut, .putBack].contains($0.command) }), offer.isEnabled else { return NSSound.beep() }
            perform(offer.command, on: list.chosen)
        }
        list.onMove = { [weak self] in self?.move($0, to: $1, isStep: false) }
        list.actions = { [weak self] in self?.spokenActions($0) ?? [] }
        text.onScene = { [weak self] in self?.begin(.scene, at: $0) }
        text.onChapter = { [weak self] in self?.begin(.chapter, at: $0) }
        for child in [list, text, words] as [NSViewController] { addChild(child) }
        buildDetail()

        let back = LookOverBackView(frame: NSRect(x: 0, y: 0, width: 1080, height: 760))
        back.onCancel = { [weak self] in self?.leave(nil) }
        back.onFinish = { [weak self] in self?.finish(nil) }
        for view in [list.view, side, detail] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            rowsView.addSubview(view)
        }
        for view in [header, line, rowsView, words.view] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            back.addSubview(view)
        }
        wide = [
            list.view.widthAnchor.constraint(equalTo: rowsView.widthAnchor, multiplier: 0.36), list.view.bottomAnchor.constraint(equalTo: rowsView.bottomAnchor),
            side.topAnchor.constraint(equalTo: rowsView.topAnchor), side.bottomAnchor.constraint(equalTo: rowsView.bottomAnchor),
            side.leadingAnchor.constraint(equalTo: list.view.trailingAnchor), side.widthAnchor.constraint(equalToConstant: 1),
            detail.topAnchor.constraint(equalTo: rowsView.topAnchor), detail.leadingAnchor.constraint(equalTo: side.trailingAnchor),
        ]
        narrow = [
            list.view.trailingAnchor.constraint(equalTo: rowsView.trailingAnchor),
            list.view.heightAnchor.constraint(equalTo: rowsView.heightAnchor, multiplier: 0.42),
            side.topAnchor.constraint(equalTo: list.view.bottomAnchor), side.heightAnchor.constraint(equalToConstant: 1),
            side.leadingAnchor.constraint(equalTo: rowsView.leadingAnchor), side.trailingAnchor.constraint(equalTo: rowsView.trailingAnchor),
            detail.topAnchor.constraint(equalTo: side.bottomAnchor), detail.leadingAnchor.constraint(equalTo: rowsView.leadingAnchor),
        ]
        let safe = back.safeAreaLayoutGuide
        var rules = [
            header.topAnchor.constraint(equalTo: safe.topAnchor), header.leadingAnchor.constraint(equalTo: back.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: back.trailingAnchor),
            line.topAnchor.constraint(equalTo: header.bottomAnchor), line.leadingAnchor.constraint(equalTo: back.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: back.trailingAnchor),
            list.view.topAnchor.constraint(equalTo: rowsView.topAnchor), list.view.leadingAnchor.constraint(equalTo: rowsView.leadingAnchor),
            detail.trailingAnchor.constraint(equalTo: rowsView.trailingAnchor), detail.bottomAnchor.constraint(equalTo: rowsView.bottomAnchor),
            facts.widthAnchor.constraint(equalTo: header.widthAnchor, constant: -40),
        ]
        for view in [rowsView, words.view] {
            rules += [
                view.topAnchor.constraint(equalTo: line.bottomAnchor), view.bottomAnchor.constraint(equalTo: back.bottomAnchor),
                view.leadingAnchor.constraint(equalTo: back.leadingAnchor), view.trailingAnchor.constraint(equalTo: back.trailingAnchor),
            ]
        }
        NSLayoutConstraint.activate(rules)
        view = back
        fitWidth()
        showPane()
        refresh()
        arrangement.observe { [weak self] in self?.refresh() }
        list.choose(arrangement.rows.first.map { [$0] } ?? [])
    }

    private func buildDetail() {
        titleField.font = .preferredFont(forTextStyle: .title3)
        titleField.lineBreakMode = .byTruncatingTail
        titleField.cell?.isScrollable = true
        titleField.delegate = self
        titleField.setAccessibilityLabel("Title")
        titleField.setAccessibilityIdentifier("LookOverTitle")
        why.font = .preferredFont(forTextStyle: .callout)
        why.textColor = quiet
        why.isSelectable = false
        let line = NSBox()
        line.boxType = .separator
        for view in [titleField, why, buttons, line, text.view] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.setContentCompressionResistancePriority(.init(1), for: .horizontal)
            detail.addSubview(view)
        }
        var rules = [titleField, why, buttons].flatMap { view in [
            view.leadingAnchor.constraint(equalTo: detail.leadingAnchor, constant: 20), view.trailingAnchor.constraint(equalTo: detail.trailingAnchor, constant: -20),
        ] }
        rules += [
            titleField.topAnchor.constraint(equalTo: detail.topAnchor, constant: 12), why.topAnchor.constraint(equalTo: titleField.bottomAnchor, constant: 6),
            buttons.topAnchor.constraint(equalTo: why.bottomAnchor, constant: 10), line.topAnchor.constraint(equalTo: buttons.bottomAnchor, constant: 12),
            line.leadingAnchor.constraint(equalTo: detail.leadingAnchor), line.trailingAnchor.constraint(equalTo: detail.trailingAnchor),
            text.view.topAnchor.constraint(equalTo: line.bottomAnchor), text.view.bottomAnchor.constraint(equalTo: detail.bottomAnchor),
            text.view.leadingAnchor.constraint(equalTo: detail.leadingAnchor), text.view.trailingAnchor.constraint(equalTo: detail.trailingAnchor),
        ]
        NSLayoutConstraint.activate(rules)
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        fitWidth()
    }

    /// Below this the text would have too little room beside the list, so it goes under it.
    private static let leastWidth: CGFloat = 720

    private func fitWidth() {
        let isNarrow = view.bounds.width < Self.leastWidth
        guard isNarrow != self.isNarrow else { return }
        self.isNarrow = isNarrow
        NSLayoutConstraint.deactivate(isNarrow ? wide : narrow)
        NSLayoutConstraint.activate(isNarrow ? narrow : wide)
        // Both labels in full need more room than the smallest window has.
        panes.setLabel(isNarrow ? "Chapters" : "Chapters and scenes", forSegment: 0)
    }

    func focus() { if pane == .rows { list.focus() } else { view.window?.makeFirstResponder(words.text) } }

    // MARK: Showing

    private func showPane() {
        panes.selectedSegment = pane.rawValue
        rowsView.isHidden = pane != .rows
        words.view.isHidden = pane != .report
    }

    @objc private func changePane() {
        endNaming()
        pane = Pane(rawValue: panes.selectedSegment) ?? .rows
        showPane()
    }

    private func refresh() {
        list.refresh()
        let isOn = arrangement.blankLinesSeparate
        blankLines.state = isOn.map { $0 ? .on : .off } ?? .mixed
        showChosen(keepsPlace: true)
        count()
    }

    /// The words come a moment later in a long book. The rest never waits for them.
    private func count() {
        let project = arrangement.project
        if summary.stringValue.isEmpty { summary.stringValue = " " }
        counting?.cancel()
        counting = Task { [weak self, counter] in
            let counts = await counter.count(project)
            guard !Task.isCancelled, let self else { return }
            summary.stringValue = BookSummary(project, words: counts.words(in: .book)).title
            list.show(counts)
        }
    }

    private func showChosen(keepsPlace: Bool) {
        let rows = list.chosen
        guard let row = rows.first, let item = arrangement.contents.item(row) else {
            // What was chosen is gone, so the one in its place is next.
            let all = arrangement.rows
            if !all.isEmpty { return list.choose([all[min(lastIndex, all.count - 1)]]) }
            return
        }
        lastIndex = arrangement.rows.firstIndex(of: row) ?? 0
        let isSame = shown == row && keepsPlace
        shown = row
        if titleField.currentEditor() == nil || !isSame {
            titleField.isEditable = rows.count == 1 && arrangement.moves(row) != nil && !isBusy
            titleField.stringValue = rows.count > 1 ? "\(rows.count) rows" : item.hasOwnTitle ? item.title : ""
            titleField.placeholderString = item.name
        }
        why.stringValue = rows.count > 1 ? "The text is that of the first." : arrangement.reason(for: row) ?? " "
        buttons.show(arrangement.offers(for: rows).map(button))
        text.show(arrangement.lines(of: row), chapterName: arrangement.chapterName, keepsPlace: isSame)
    }

    private func button(_ offer: Arrangement.Offer) -> NSButton {
        let button = OfferButton(offer) { [weak self] in
            guard let self else { return }
            perform($0, on: list.chosen)
        }
        button.isEnabled = offer.isEnabled && !isBusy
        return button
    }

    // MARK: Changing

    private func attempt(_ body: () throws -> Arrangement.Row?) -> Bool {
        guard !isBusy else { return false }
        endNaming()
        do {
            if let next = try body() { list.choose([next]) }
            return true
        } catch {
            NSSound.beep()
            return false
        }
    }

    private func perform(_ command: Arrangement.Command, on rows: [Arrangement.Row]) {
        var said = ""
        let isDone = attempt {
            let done = try arrangement.perform(command, on: rows)
            said = done.words
            return done.row
        }
        if isDone { say(said) }
    }

    private enum Beginning { case scene, chapter }

    private func begin(_ what: Beginning, at block: BlockID) {
        let isDone = attempt { what == .scene ? try arrangement.beginScene(at: block) : try arrangement.beginChapter(at: block) }
        if isDone { say(what == .scene ? "A new scene begins here" : "A new \(arrangement.chapterName) begins here") }
    }

    private func move(_ moves: Moves, to slot: Slot, isStep: Bool) {
        if attempt({ try arrangement.move(moves, to: slot, isStep: isStep) }) { say("Moved") }
    }

    func step(_ step: RowStep) {
        guard pane == .rows, list.chosen.count == 1, let moves = arrangement.moves(list.chosen[0]), let slot = moves.step(step.change)
        else { return NSSound.beep() }
        move(moves, to: slot, isStep: true)
    }

    @objc private func answerBlankLines() {
        let answer = arrangement.blankLinesSeparate != true
        if !attempt({ try arrangement.setBlankLines(separate: answer); return nil }) { refresh() }
    }

    private func spokenActions(_ row: Arrangement.Row) -> [NSAccessibilityCustomAction] {
        func action(_ name: String, _ act: @escaping (LookOverController) -> Void) -> NSAccessibilityCustomAction {
            NSAccessibilityCustomAction(name: name) { [weak self] in
                MainActor.assumeIsolated { if let self { act(self) } }
                return true
            }
        }
        var actions = arrangement.offers(for: [row]).filter(\.isEnabled).map { offer in action(offer.title) { $0.perform(offer.command, on: [row]) } }
        for (name, change) in [("Move up", -1), ("Move down", 1)] where arrangement.moves(row)?.step(change) != nil {
            actions.append(action(name) { me in
                // The rows may have changed since the actions were read out.
                guard let moves = me.arrangement.moves(row), let slot = moves.step(change) else { return }
                me.move(moves, to: slot, isStep: true)
            })
        }
        return actions
    }

    // MARK: Naming

    private func beginNaming() {
        guard titleField.isEditable else { return NSSound.beep() }
        view.window?.makeFirstResponder(titleField)
        titleField.currentEditor()?.selectAll(nil)
    }

    /// Whatever is typed in the field counts, wherever the author goes next.
    private func endNaming() { if titleField.currentEditor() != nil { list.focus() } }

    // MARK: Leaving

    @objc func finish(_ sender: Any?) {
        guard !isBusy else { return }
        endNaming()
        onFinish()
    }

    @objc func leave(_ sender: Any?) {
        guard !isBusy else { return }
        endNaming()
        guard arrangement.isChanged, let window = view.window else { return onLeave() }
        let alert = NSAlert()
        alert.messageText = "Leave without your changes?"
        alert.informativeText = "What you changed here isn’t in the book yet."
        alert.addButton(withTitle: "Go on")
        alert.addButton(withTitle: "Leave").hasDestructiveAction = true
        alert.beginSheetModal(for: window) { [weak self] in if $0 == .alertSecondButtonReturn { self?.onLeave() } }
    }

    private func showBusy() {
        view.window?.toolbar?.validateVisibleItems()
        showChosen(keepsPlace: true)
        blankLines.isEnabled = !isBusy
        showingSign?.cancel()
        sign.isHidden = true
        guard isBusy else { return sign.stopAnimation(nil) }
        // Most books are done before this.
        showingSign = Task { [weak self] in
            try await Task.sleep(for: .milliseconds(700))
            self?.sign.isHidden = false
            self?.sign.startAnimation(nil)
        }
    }

    private func say(_ words: String) {
        NSAccessibility.post(element: view.window ?? NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: words, .priority: NSAccessibilityPriorityLevel.medium.rawValue,
        ])
    }

    // MARK: The menu bar

    @objc func undo(_ sender: Any?) { if isBusy || !arrangement.undo() { NSSound.beep() } }
    @objc func redo(_ sender: Any?) { if isBusy || !arrangement.redo() { NSSound.beep() } }
    /// The same commands as while writing, for the paragraph chosen in the text.
    @objc func newScene(_ sender: Any?) { if let line = text.chosen, line.canBeginScene { begin(.scene, at: line.id) } else { NSSound.beep() } }
    @objc func addSection(_ sender: Any?) { if let line = text.chosen, line.canBeginChapter { begin(.chapter, at: line.id) } else { NSSound.beep() } }
    @objc func renameRow(_ sender: Any?) { beginNaming() }
}

extension LookOverController: NSTextFieldDelegate {
    func controlTextDidEndEditing(_ notification: Notification) {
        guard let shown, titleField.isEditable else { return }
        let title = titleField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        do { try arrangement.rename(shown, to: title) } catch { NSSound.beep() }
        let movement = (notification.userInfo?[NSText.movementUserInfoKey] as? Int).flatMap(NSTextMovement.init(rawValue:))
        // The field is still giving up the keyboard.
        if movement == .return { DispatchQueue.main.async { [weak self] in self?.list.focus() } }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard command == #selector(NSResponder.cancelOperation(_:)), let shown, let item = arrangement.contents.item(shown) else { return false }
        titleField.stringValue = item.hasOwnTitle ? item.title : ""
        list.focus()
        return true
    }
}

extension LookOverController: NSMenuItemValidation, NSToolbarItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(undo(_:)):
            item.title = arrangement.undoName.map { "Undo \($0)" } ?? "Undo"
            return arrangement.undoName != nil && !isBusy
        case #selector(redo(_:)):
            item.title = arrangement.redoName.map { "Redo \($0)" } ?? "Redo"
            return arrangement.redoName != nil && !isBusy
        case #selector(newScene(_:)): return pane == .rows && text.chosen?.canBeginScene == true
        case #selector(addSection(_:)): return pane == .rows && text.chosen?.canBeginChapter == true
        case #selector(renameRow(_:)): return pane == .rows && titleField.isEditable
        default: return true
        }
    }

    func validateToolbarItem(_ item: NSToolbarItem) -> Bool { !isBusy }
}

/// The buttons while looking a book over.
final class LookOverToolbar: NSObject, NSToolbarDelegate {
    private weak var controller: LookOverController?
    private let finish: String, tip: String
    private static let cancel = NSToolbarItem.Identifier("Cancel"), done = NSToolbarItem.Identifier("Done")

    init(_ controller: LookOverController, finish: String, tip: String) {
        self.controller = controller
        self.finish = finish
        self.tip = tip
    }

    func make() -> NSToolbar {
        let toolbar = NSToolbar(identifier: "LookOver")
        toolbar.delegate = self
        toolbar.displayMode = .iconAndLabel
        toolbar.allowsUserCustomization = false
        return toolbar
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.flexibleSpace, Self.cancel, Self.done] }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(toolbar) }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar isInserted: Bool
    ) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.target = controller
        item.isBordered = true
        item.visibilityPriority = .high
        if identifier == Self.cancel {
            item.title = "Cancel"
            item.toolTip = "Leave everything as it was  esc"
            item.action = #selector(LookOverController.leave(_:))
        } else {
            item.title = finish
            item.toolTip = "\(tip)  ⌘↩"
            item.action = #selector(LookOverController.finish(_:))
            item.style = .prominent
        }
        return item
    }
}

/// A button for one offer, with its shortcut.
private final class OfferButton: NSButton {
    private let act: (Arrangement.Command) -> Void
    private let command: Arrangement.Command

    init(_ offer: Arrangement.Offer, _ act: @escaping (Arrangement.Command) -> Void) {
        self.act = act
        command = offer.command
        super.init(frame: .zero)
        title = offer.title
        bezelStyle = .push
        target = self
        action = #selector(press)
        // Delete works in the list. As a shortcut of the button it would also be taken from the field of the title.
        let shortcut: String? = switch offer.command {
        case .join: "⌘J"
        case .leaveOut, .putBack: "⌫"
        case .becomeChapter, .useFirstLine: nil
        }
        if offer.command == .join {
            keyEquivalent = "j"
            keyEquivalentModifierMask = .command
        }
        toolTip = [offer.help, shortcut].compactMap { $0 }.joined(separator: "  ")
        setAccessibilityHelp(offer.help)
        setAccessibilityIdentifier("Offer \(offer.command)")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    @objc private func press() { act(command) }
}

/// A line of a hair's width that can stand or lie. A system one keeps the direction it had first.
final class Hairline: NSView {
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor.separatorColor.cgColor }
    override func isAccessibilityElement() -> Bool { false }
}

/// Buttons side by side, and on the next line where there is no more room.
final class WrappingRow: NSView {
    private let gap: CGFloat = 8
    private var height: NSLayoutConstraint?

    override var isFlipped: Bool { true }

    func show(_ views: [NSView]) {
        let focused = window?.firstResponder as? NSView
        let index = focused.flatMap { subviews.firstIndex(of: $0) }
        subviews.forEach { $0.removeFromSuperview() }
        views.forEach(addSubview)
        // A button that was pressed with the keyboard is a new one now.
        if let index, views.indices.contains(index) { window?.makeFirstResponder(views[index]) }
        needsLayout = true
        place()
    }

    override func layout() {
        super.layout()
        place()
    }

    private func place() {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        for view in subviews {
            let size = view.intrinsicContentSize, width = min(size.width, max(bounds.width, 1))
            if x > 0, x + width > bounds.width {
                x = 0
                y += line + gap
                line = 0
            }
            view.frame = NSRect(x: x, y: y, width: width, height: size.height)
            x += width + gap
            line = max(line, size.height)
        }
        if height == nil {
            height = heightAnchor.constraint(equalToConstant: 0)
            height?.isActive = true
        }
        if height?.constant != y + line { height?.constant = y + line }
    }
}

/// The colour of the page, Escape to leave, and ⌘Return when done.
private final class LookOverBackView: NSView {
    var onCancel: () -> Void = {}
    var onFinish: () -> Void = {}
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor.textBackgroundColor.cgColor }
    override func cancelOperation(_ sender: Any?) { onCancel() }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.specialKey == .carriageReturn, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            onFinish()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
