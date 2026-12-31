import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

/// Everything that was found in the project, chapter by chapter, in the sidebar's place. When replacing, every row shows
/// its sentence as it will be, and only what is ticked is replaced.
final class FindListController: NSViewController {
    weak var owner: FindController?

    enum Row: Equatable {
        /// By their place in `FindResult`.
        case chapter(Int), match(Int)
    }

    private var rows: [Row] = []
    private var search: BookSearch? { owner?.search }
    private var isMarking = false

    private let field = FindField(), new = ReplaceField(), removing = ReplaceLine()
    private let status = NSTextField(labelWithString: "")
    private let replaceSwitch = ReplaceSwitch()
    private let table = NSTableView(), scroll = NSScrollView()
    private let nothing = NSTextField(wrappingLabelWithString: "")
    private let every = NSButton(checkboxWithTitle: "All", target: nil, action: nil)
    private let replace = NSButton(title: "Replace", target: nil, action: nil)
    private let head = NSStackView(), foot = NSStackView()

    // MARK: Building

    override func loadView() {
        field.hasListBelow = true
        field.placeholderString = "Find in project"
        field.setAccessibilityLabel("Find in project")
        field.onLook = { [weak self] in self?.owner?.look($0) }
        field.onStep = { [weak self] in self?.owner?.step($0) }
        field.onClose = { [weak self] in self?.owner?.close() }
        new.onChange = { [weak self] in self?.search?.replace(with: $0) }
        // Return never replaces everywhere at once. That is what the button is for.
        new.onReturn = { [weak self] in self?.owner?.step(true) }
        new.onClose = { [weak self] in self?.owner?.close() }
        removing.onRemove = { [weak self] in self?.search?.remove($0) }
        for part in [new, removing] { part.isHidden = true }

        status.font = SidebarFooter.font
        status.textColor = RowLook.quiet
        status.lineBreakMode = .byTruncatingTail
        status.setContentHuggingPriority(.init(1), for: .horizontal)
        status.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        status.setAccessibilityIdentifier("FindStatus")
        replaceSwitch.target = self
        replaceSwitch.action = #selector(toggleReplacing)
        let done = NSButton(title: "Done", target: self, action: #selector(close))
        done.toolTip = "Back to the chapters"
        done.controlSize = .small
        done.setContentCompressionResistancePriority(.required, for: .horizontal)
        let line = NSStackView(views: [status, replaceSwitch, done])
        line.spacing = 6
        head.setViews([field, line, new, removing], in: .top)
        head.orientation = .vertical
        head.alignment = .width
        head.spacing = 8
        head.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 10, right: 12)

        let column = NSTableColumn(identifier: .init("Found"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .fullWidth
        table.intercellSpacing = .zero
        table.backgroundColor = .clear
        table.allowsEmptySelection = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        table.setAccessibilityLabel("Found in the project")
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets.bottom = 8

        nothing.font = .preferredFont(forTextStyle: .callout)
        nothing.textColor = RowLook.quiet
        nothing.alignment = .center
        nothing.isSelectable = false
        nothing.setAccessibilityIdentifier("NothingFound")

        every.allowsMixedState = true
        every.target = self
        every.action = #selector(toggleEvery)
        every.setAccessibilityLabel("Include all of them")
        replace.target = self
        replace.action = #selector(replaceTicked)
        replace.setAccessibilityIdentifier("ReplaceTicked")
        let space = NSView()
        space.setContentHuggingPriority(.init(1), for: .horizontal)
        foot.setViews([every, space, replace], in: .leading)
        foot.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 10, right: 12)
        foot.isHidden = true

        let back = FindBackground()
        back.onKey = { [weak self] in self?.pressed($0) ?? false }
        back.frame = NSRect(x: 0, y: 0, width: 240, height: 700)
        let edges = (0..<2).map { _ in NSBox() }
        for edge in edges { edge.boxType = .separator }
        let body = NSStackView(views: [head, edges[0], scroll, edges[1], foot])
        body.orientation = .vertical
        body.alignment = .width
        body.spacing = 0
        body.detachesHiddenViews = true
        footEdge = edges[1]
        edges[1].isHidden = true
        for view in [body, nothing] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            back.addSubview(view)
        }
        NSLayoutConstraint.activate([
            body.topAnchor.constraint(equalTo: back.safeAreaLayoutGuide.topAnchor), body.bottomAnchor.constraint(equalTo: back.bottomAnchor),
            body.leadingAnchor.constraint(equalTo: back.leadingAnchor), body.trailingAnchor.constraint(equalTo: back.trailingAnchor),
            nothing.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 32),
            nothing.leadingAnchor.constraint(equalTo: back.leadingAnchor, constant: 20),
            nothing.trailingAnchor.constraint(equalTo: back.trailingAnchor, constant: -20),
        ])
        view = back
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.group)
        view.setAccessibilityLabel("Find in project")
        view.setAccessibilityIdentifier("FindList")
    }

    private var footEdge: NSView?

    func focus() { view.window?.makeFirstResponder(field) }

    // MARK: Showing

    func show(_ search: BookSearch, _ event: BookSearch.Event) {
        loadViewIfNeeded()
        field.show(search.query)
        new.show(search.replacement)
        status.stringValue = search.status
        replaceSwitch.isHidden = owner?.canReplace != true
        replaceSwitch.state = search.isReplacing ? .on : .off
        showReplacing(search.isReplacing)
        showButton(search)
        switch event {
        case .found, .followed: showRows(search, isNew: event == .found)
        case .planned: refresh()
        case .moved, .waiting: break
        }
        markCurrent(search, scrolls: event != .planned)

        // Not while the first answer is on its way: it would only flash.
        let isAnswered = search.result.query == search.query
        nothing.isHidden = !search.result.matches.isEmpty || !(isAnswered || search.query.isEmpty)
        nothing.stringValue = search.query.isEmpty
            ? "Finds words anywhere in the project: in the text, titles, footnotes and captions."
            : search.nothingFound(in: "this project")
    }

    private func showButton(_ search: BookSearch) {
        let count = search.plan?.count ?? 0, places = search.result.matches.count
        replace.title = count == 0 ? search.verb : "\(search.verb) \(count.formatted())"
        removing.show(search)
        replace.isEnabled = count > 0 && !search.isAtWork
        replace.toolTip = search.plan?.summary
        every.isEnabled = places > 0 && !search.isAtWork
        every.state = search.leftOut.isEmpty ? .on : search.leftOut.count >= places ? .off : .mixed
    }

    private func showReplacing(_ isShown: Bool) {
        guard new.isHidden == isShown else { return }
        let parts = [new, removing, foot, footEdge].compactMap { $0 as NSView? }
        guard view.window?.isVisible == true, !Motion.isReduced else { return parts.forEach { $0.isHidden = !isShown } }
        NSAnimationContext.runAnimationGroup { context in
            Motion.settle(context, 0.25)
            context.allowsImplicitAnimation = true
            for part in parts { part.animator().isHidden = !isShown }
            view.layoutSubtreeIfNeeded()
        }
    }

    private func showRows(_ search: BookSearch, isNew: Bool) {
        let old = rows
        rows = search.result.chapters.enumerated().flatMap { index, chapter in [.chapter(index)] + chapter.matches.map(Row.match) }
        // While the author writes, most of what was found stays the same.
        if !isNew, rows == old { return refresh() }
        isMarking = true
        table.reloadData()
        isMarking = false
        if isNew { table.scroll(NSPoint(x: 0, y: -scroll.contentInsets.top)) }
    }

    /// Only what is seen. The other rows are made when they come into view.
    private func refresh() {
        table.enumerateAvailableRowViews { view, row in
            if let cell = view.view(atColumn: 0) as? NSView { self.fill(cell, row) }
        }
    }

    private func markCurrent(_ search: BookSearch, scrolls: Bool) {
        // Every chapter before it has a row of its own.
        let row = search.current.flatMap { current in
            search.result.chapters.firstIndex { $0.matches.contains(current) }.map { current + $0 + 1 }
        }
        guard table.selectedRow != row ?? -1 else { return }
        isMarking = true
        if let row {
            table.selectRowIndexes([row], byExtendingSelection: false)
            if scrolls { table.scrollRowToVisible(row) }
        } else {
            table.deselectAll(nil)
        }
        isMarking = false
    }

    // MARK: What the author does

    @objc private func close() { owner?.close() }
    @objc private func replaceTicked() { owner?.replaceAll() }

    @objc private func toggleReplacing() {
        search?.show(isReplacing: replaceSwitch.state == .on)
        if replaceSwitch.state == .on { view.window?.makeFirstResponder(new) } else { focus() }
    }

    @objc private func toggleEvery() {
        guard let search else { return }
        // From some or none to all, and from all to none.
        search.leaveOut(search.result.matches.lazy.map(\.id), search.leftOut.isEmpty)
    }

    /// The row that is shown already can be clicked again, to go back to it.
    @objc private func clicked() {
        if case .match(let index)? = row(table.clickedRow), index == search?.current { search?.go(to: index) }
    }

    private func row(_ index: Int) -> Row? { rows.indices.contains(index) ? rows[index] : nil }

    private func ids(_ row: Row) -> [FindMatch.ID] {
        guard let result = search?.result else { return [] }
        return switch row {
        case .chapter(let index): result.matches[result.chapters[index].matches].map(\.id)
        case .match(let index): [result.matches[index].id]
        }
    }

    private func tick(_ row: Row) {
        guard let search, search.isReplacing else { return }
        let ids = ids(row)
        search.leaveOut(ids, ids.allSatisfy { !search.leftOut.contains($0) })
    }

    /// Keys in the list itself.
    private func pressed(_ event: NSEvent) -> Bool {
        guard view.window?.firstResponder === table, event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return false }
        switch event.charactersIgnoringModifiers {
        case " ":
            guard let row = row(table.selectedRow), search?.isReplacing == true else { return false }
            tick(row)
        case "\r": if let match = search?.currentMatch { owner?.enter(match) }
        case "\u{1B}": owner?.close()
        default: return false
        }
        return true
    }
}

extension FindController {
    /// To the words on the page, while the list stays.
    func enter(_ match: FindMatch) { split.editor?.enter(match) }
}

extension FindListController: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    /// The same for every row of a kind, so that a list of thousands is there at once and its scroll bar tells the truth.
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard case .match(let index)? = self.row(row), let result = search?.result else { return FoundChapterCell.height }
        return switch result.matches[index].text.kind {
        case .words: FoundCell.height
        case .title, .sceneTitle: FoundCell.heightOfTitle
        case .footnote, .caption: FoundCell.heightWithPlace
        }
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        if case .match? = self.row(row) { true } else { false }
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { ListRowView(air: 1) }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard let kind = self.row(row) else { return nil }
        let cell: NSView
        switch kind {
        case .chapter: cell = tableView.makeView(withIdentifier: FoundChapterCell.id, owner: nil) ?? FoundChapterCell()
        case .match: cell = tableView.makeView(withIdentifier: FoundCell.id, owner: nil) ?? FoundCell()
        }
        fill(cell, row)
        return cell
    }

    private func fill(_ cell: NSView, _ index: Int) {
        guard let search, let row = row(index) else { return }
        let out = search.leftOut, ids = search.isReplacing ? ids(row) : []
        let count = out.isEmpty ? 0 : ids.count { out.contains($0) }
        let tick: NSControl.StateValue? = !search.isReplacing ? nil : count == 0 ? .on : count == ids.count ? .off : .mixed
        switch row {
        case .chapter(let index):
            let chapter = search.result.chapters[index], cell = cell as? FoundChapterCell
            cell?.show(chapter.name, chapter.matches.count, tick)
            cell?.onTick = { [weak self] in self?.tick(row) }
        case .match(let index):
            let match = search.result.matches[index], cell = cell as? FoundCell
            let sentence = FoundSentence(index, in: search.result, search.plan)
            let isTitle = switch match.text.kind {
            case .title, .sceneTitle: true
            case .words, .footnote, .caption: false
            }
            cell?.show(sentence, search.result.chapter(ofMatch: index)?.place(of: match), isTitle: isTitle, tick, isAlreadySo: search.plan?.isAlreadySo(match) == true)
            cell?.onTick = { [weak self] in self?.tick(row) }
        }
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isMarking, case .match(let index)? = row(table.selectedRow) else { return }
        search?.go(to: index)
    }
}

/// The colour of the sidebar. Keys that the list has no use for come by here.
private final class FindBackground: NSView {
    var onKey: (NSEvent) -> Bool = { _ in false }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = RowLook.tint.cgColor }
    override func keyDown(with event: NSEvent) { if !onKey(event) { super.keyDown(with: event) } }
}
