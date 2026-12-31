import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession
import WordOpening

/// The chapters and scenes of a book being looked over, each with the reason it begins where it does.
final class LookOverList: NSViewController {
    typealias Row = Arrangement.Row

    /// Stays the same while its text changes, so the outline view knows it again.
    private final class Node: NSObject {
        var item: ContentsItem
        var children: [Node] = []
        weak var parent: Node?

        init(_ item: ContentsItem, _ parent: Node?) {
            self.item = item
            self.parent = parent
            super.init()
            children = item.children.map { Node($0, self) }
        }
    }

    var onChoose: () -> Void = {}
    /// Return, or two clicks.
    var onName: () -> Void = {}
    /// Delete.
    var onRemove: () -> Void = {}
    var onMove: (Moves, Slot) -> Void = { _, _ in }
    /// For VoiceOver, which can't press the buttons beside a row and stay on it.
    var actions: (Row) -> [NSAccessibilityCustomAction] = { _ in [] }

    private let arrangement: Arrangement
    private var nodes: [Node] = []
    private var counts: WordCounts?
    private var areScenesShown: Bool
    private var isQuiet = false
    private var dragging: Moves?
    private var landingSlot: Slot?
    private let outline = LookOverOutline()
    private let scroll = NSScrollView(), landing = LandingMark()
    private let fold = FooterButton()

    /// With more rows than this, only the chapters are listed at first, so a long book can be seen as a whole.
    private static let fewRows = 80

    init(_ arrangement: Arrangement) {
        self.arrangement = arrangement
        areScenesShown = arrangement.rows.count <= Self.fewRows
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let column = NSTableColumn(identifier: .init("Row"))
        column.resizingMask = .autoresizingMask
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.headerView = nil
        outline.style = .plain
        outline.backgroundColor = .clear
        outline.rowHeight = LookOverCell.height
        outline.intercellSpacing = NSSize(width: 0, height: 2)
        outline.indentationPerLevel = 14
        outline.floatsGroupRows = false
        outline.allowsMultipleSelection = true
        outline.autosaveExpandedItems = false
        outline.dataSource = self
        outline.delegate = self
        outline.target = self
        outline.doubleAction = #selector(nameRow)
        outline.onReturn = { [weak self] in self?.onName() }
        outline.onDelete = { [weak self] in self?.onRemove() }
        outline.registerForDraggedTypes([.sidebarRow])
        outline.setDraggingSourceOperationMask(.move, forLocal: true)
        outline.setDraggingSourceOperationMask([], forLocal: false)
        outline.draggingDestinationFeedbackStyle = .none
        outline.onDragOut = { [weak self] in self?.land(nil) }
        outline.setAccessibilityLabel("Chapters and scenes")
        outline.setAccessibilityIdentifier("LookOverRows")
        scroll.documentView = outline
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
        scroll.scrollerInsets = NSEdgeInsets(top: -8, left: 0, bottom: -8, right: 0)
        fold.target = self
        fold.action = #selector(toggleScenes)
        fold.setAccessibilityIdentifier("ToggleScenes")

        let back = TintedView(frame: NSRect(x: 0, y: 0, width: 340, height: 600)), line = NSBox()
        line.boxType = .separator
        for view in [scroll, landing, line, fold] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            back.addSubview(view)
        }
        var rules = [scroll, landing].flatMap { view in [
            view.topAnchor.constraint(equalTo: back.topAnchor), view.bottomAnchor.constraint(equalTo: line.topAnchor),
            view.leadingAnchor.constraint(equalTo: back.leadingAnchor), view.trailingAnchor.constraint(equalTo: back.trailingAnchor),
        ] }
        rules += [
            line.leadingAnchor.constraint(equalTo: back.leadingAnchor), line.trailingAnchor.constraint(equalTo: back.trailingAnchor),
            fold.topAnchor.constraint(equalTo: line.bottomAnchor, constant: 6),
            fold.bottomAnchor.constraint(equalTo: back.bottomAnchor, constant: -6),
            fold.leadingAnchor.constraint(equalTo: back.leadingAnchor, constant: 8),
        ]
        NSLayoutConstraint.activate(rules)
        view = back
        nodes = arrangement.contents.zones.map { Node($0, nil) }
        outline.reloadData()
        unfold(nodes)
        showFold()
    }

    // MARK: Showing

    /// The rows as they are now. Only what differs moves.
    func refresh() {
        isQuiet = true
        defer { isQuiet = false }
        NSAnimationContext.runAnimationGroup { context in
            Motion.settle(context, animates ? 0.28 : 0)
            outline.beginUpdates()
            change(nil, to: arrangement.contents.zones, animates ? [.effectFade, .slideDown] : [])
            outline.endUpdates()
        }
        // A reason can change although the row did not.
        eachCell { fill($0, $1) }
        showFold()
    }

    func show(_ counts: WordCounts) {
        self.counts = counts
        eachCell { fill($0, $1) }
    }

    private func eachCell(_ body: (LookOverCell, Node) -> Void) {
        outline.enumerateAvailableRowViews { view, index in
            if let cell = view.view(atColumn: 0) as? LookOverCell, let node = self.outline.item(atRow: index) as? Node { body(cell, node) }
        }
    }

    private var animates: Bool { view.window?.isVisible == true && !Motion.isReduced }

    private func change(_ parent: Node?, to items: [ContentsItem], _ effect: NSTableView.AnimationOptions) {
        var list = parent?.children ?? nodes
        func store() { if let parent { parent.children = list } else { nodes = list } }
        for change in items.map(\.id).difference(from: list.map(\.item.id)) {
            switch change {
            case .remove(let index, _, _):
                list.remove(at: index)
                store()
                outline.removeItems(at: [index], inParent: parent, withAnimation: effect)
            case .insert(let index, let id, _):
                guard let item = items.first(where: { $0.id == id }) else { continue }
                list.insert(Node(item, parent), at: index)
                store()
                outline.insertItems(at: [index], inParent: parent, withAnimation: effect)
                unfold([list[index]])
            }
        }
        for (node, item) in zip(list, items) where node.item != item {
            let hadChildren = !node.children.isEmpty
            change(node, to: item.children, effect)
            node.item = item
            outline.reloadItem(node)
            if !hadChildren { unfold([node]) }
        }
    }

    /// Headings and parts are always open. Scenes are listed if the author wants to see them.
    private func unfold(_ nodes: [Node]) {
        for node in nodes where !node.children.isEmpty {
            if areScenesShown || !holdsOnlyScenes(node) { outline.expandItem(node) } else { outline.collapseItem(node) }
            unfold(node.children)
        }
    }

    private func holdsOnlyScenes(_ node: Node) -> Bool {
        guard case .section = node.item.id else { return false }
        return node.children.allSatisfy { if case .scene = $0.item.id { true } else { false } }
    }

    private func showFold() {
        fold.isHidden = !arrangement.rows.contains { if case .scene = $0 { true } else { false } }
        fold.show(areScenesShown ? "Hide scenes" : "Show scenes")
    }

    @objc private func toggleScenes() {
        areScenesShown.toggle()
        let chosen = self.chosen
        unfold(nodes)
        choose(chosen.map { row in
            if !areScenesShown, case .scene(_, let home) = row { return .section(home) }
            return row
        })
        showFold()
    }

    // MARK: Choosing

    var chosen: [Row] { outline.selectedRowIndexes.compactMap { (outline.item(atRow: $0) as? Node)?.item.id } }

    func choose(_ rows: [Row]) {
        var indexes = IndexSet()
        for node in rows.compactMap({ find(nodes, $0) }) {
            var parent = node.parent, holders: [Node] = []
            while let holder = parent {
                holders.append(holder)
                parent = holder.parent
            }
            for holder in holders.reversed() where !outline.isItemExpanded(holder) { outline.expandItem(holder) }
            let index = outline.row(forItem: node)
            if index >= 0 { indexes.insert(index) }
        }
        isQuiet = true
        outline.selectRowIndexes(indexes, byExtendingSelection: false)
        isQuiet = false
        if let first = indexes.first { outline.scrollRowToVisible(first) }
        onChoose()
    }

    func focus() { view.window?.makeFirstResponder(outline) }
    var hasFocus: Bool { view.window?.firstResponder === outline }

    private func find(_ nodes: [Node], _ id: Row) -> Node? {
        for node in nodes {
            if node.item.id == id { return node }
            if let found = find(node.children, id) { return found }
        }
        return nil
    }

    @objc private func nameRow() { if outline.clickedRow >= 0, !chosen.isEmpty { onName() } }

    private func fill(_ cell: LookOverCell, _ node: Node) {
        let count: Int? = switch node.item.id {
        case .zone: nil
        case .section(let id): counts?.words(in: .section(id))
        case .scene(let id, _): counts?.words(in: .scene(id))
        }
        let row = node.item.id
        cell.show(node.item, reason: arrangement.reason(for: row), words: count) { [weak self] in self?.actions(row) ?? [] }
    }
}

extension LookOverList: NSOutlineViewDataSource, NSOutlineViewDelegate {
    private func children(_ item: Any?) -> [Node] { (item as? Node)?.children ?? (item == nil ? nodes : []) }
    private func isHeading(_ item: Any) -> Bool { if case .zone = (item as? Node)?.item.id { true } else { false } }

    func outlineView(_ view: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int { children(item).count }
    func outlineView(_ view: NSOutlineView, child index: Int, ofItem item: Any?) -> Any { children(item)[index] }
    func outlineView(_ view: NSOutlineView, isItemExpandable item: Any) -> Bool { !children(item).isEmpty }
    func outlineView(_ view: NSOutlineView, shouldSelectItem item: Any) -> Bool { !isHeading(item) }
    func outlineView(_ view: NSOutlineView, shouldShowOutlineCellForItem item: Any) -> Bool { !isHeading(item) }
    func outlineView(_ view: NSOutlineView, shouldCollapseItem item: Any) -> Bool { !isHeading(item) }
    func outlineView(_ view: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? { LookOverRowView() }
    func outlineView(_ view: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat { isHeading(item) ? 28 : LookOverCell.height }

    func outlineView(_ view: NSOutlineView, viewFor column: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? Node else { return nil }
        let id = NSUserInterfaceItemIdentifier("LookOverCell")
        let cell = view.makeView(withIdentifier: id, owner: nil) as? LookOverCell ?? LookOverCell()
        cell.identifier = id
        fill(cell, node)
        return cell
    }

    func outlineView(_ view: NSOutlineView, typeSelectStringFor column: NSTableColumn?, item: Any) -> String? { (item as? Node)?.item.title }

    func outlineViewSelectionDidChange(_ notification: Notification) { if !isQuiet { onChoose() } }

    // MARK: Dragging

    func outlineView(_ view: NSOutlineView, pasteboardWriterForItem item: Any) -> (any NSPasteboardWriting)? {
        // One at a time: where several rows from different places would land can't be shown.
        guard let node = item as? Node, chosen.count < 2 || !chosen.contains(node.item.id), arrangement.moves(node.item.id) != nil else { return nil }
        let writer = NSPasteboardItem()
        writer.setString("", forType: .sidebarRow)
        return writer
    }

    func outlineView(_ view: NSOutlineView, draggingSession: NSDraggingSession, willBeginAt point: NSPoint, forItems items: [Any]) {
        dragging = (items.first as? Node).flatMap { arrangement.moves($0.item.id) }
    }

    func outlineView(
        _ view: NSOutlineView, validateDrop info: any NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int
    ) -> NSDragOperation {
        guard info.draggingSource as? NSOutlineView === outline, let dragging else { return [] }
        let index = index == NSOutlineViewDropOnItemIndex ? nil : index
        let target = (item as? Node) ?? nodes.prefix(index ?? nodes.count).last
        land(target.flatMap { dragging.slot(on: $0.item.id, at: item == nil ? nil : index) })
        return landingSlot == nil ? [] : .move
    }

    func outlineView(_ view: NSOutlineView, acceptDrop info: any NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
        guard let slot = landingSlot, let dragging else { return false }
        onMove(dragging, slot)
        return true
    }

    func outlineView(_ view: NSOutlineView, draggingSession: NSDraggingSession, endedAt point: NSPoint, operation: NSDragOperation) {
        dragging = nil
        land(nil)
    }

    /// Marks where the row will land: a line, or a ring around a closed row that takes it.
    private func land(_ slot: Slot?) {
        landingSlot = slot
        guard let slot, let line = dragging?.line(of: slot), let parent = find(nodes, line.row), outline.row(forItem: parent) >= 0
        else { return landing.shape = nil }
        let own = outline.row(forItem: parent)
        guard let index = line.index, outline.isItemExpanded(parent) else {
            outline.setDropItem(parent, dropChildIndex: NSOutlineViewDropOnItemIndex)
            return landing.shape = .ring(landing.convert(outline.rect(ofRow: own).insetBy(dx: SidebarRowView.inset, dy: 0), from: outline))
        }
        outline.setDropItem(parent, dropChildIndex: index)
        let y: CGFloat
        if index < parent.children.count {
            y = outline.rect(ofRow: outline.row(forItem: parent.children[index])).minY
        } else {
            var last = parent
            while outline.isItemExpanded(last), let child = last.children.last { last = child }
            y = outline.rect(ofRow: outline.row(forItem: last)).maxY
        }
        let start = 24 + CGFloat(outline.level(forRow: own)) * outline.indentationPerLevel
        let width = max(0, outline.bounds.width - 12 - start)
        landing.shape = .line(landing.convert(NSRect(x: start, y: y, width: width, height: 0), from: outline))
    }
}

private final class LookOverOutline: NSOutlineView {
    var onReturn: () -> Void = {}
    var onDelete: () -> Void = {}
    var onDragOut: () -> Void = {}

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .carriageReturn, .enter, .newline: onReturn()
        case .delete, .deleteForward, .backspace: onDelete()
        default: super.keyDown(with: event)
        }
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        super.draggingExited(sender)
        onDragOut()
    }
}

/// The selection in the app's own colour, as in the sidebar.
final class LookOverRowView: NSTableRowView {
    private let selection = SelectionView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        selection.isHidden = true
        addSubview(selection)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        selection.frame = NSRect(x: SidebarRowView.inset, y: 0, width: max(0, size.width - SidebarRowView.inset * 2), height: size.height)
    }

    override func drawSelection(in dirtyRect: NSRect) {}
    override var isSelected: Bool { didSet { update() } }
    override var isEmphasized: Bool { didSet { update() } }
    override var interiorBackgroundStyle: NSView.BackgroundStyle {
        isSelected && isEmphasized && !SelectionView.usesOwnAccent(effectiveAppearance) ? .emphasized : .normal
    }

    override func didAddSubview(_ view: NSView) {
        super.didAddSubview(view)
        update()
    }

    private func update() {
        selection.isHidden = !isSelected
        selection.isEmphasized = isEmphasized
        for case let cell as LookOverCell in subviews { cell.isOnAccent = isSelected && isEmphasized }
    }
}

/// A title, the reason below it, and how many words there are.
final class LookOverCell: NSTableCellView {
    private static let titleFont = NSFont.preferredFont(forTextStyle: .body), reasonFont = NSFont.preferredFont(forTextStyle: .subheadline)
    /// Two lines with air around them, whatever size the system gives its text.
    static let height: CGFloat = {
        let layout = NSLayoutManager()
        return ((layout.defaultLineHeight(for: titleFont) + layout.defaultLineHeight(for: reasonFont) + 13) / 4).rounded(.up) * 4
    }()

    private let title = NSTextField(labelWithString: ""), reason = NSTextField(labelWithString: ""), words = NSTextField(labelWithString: "")
    private var isHeading = false, isScene = false
    private var actions: () -> [NSAccessibilityCustomAction] = { [] }

    init() {
        super.init(frame: .zero)
        textField = title
        reason.font = Self.reasonFont
        words.font = .monospacedDigitSystemFont(ofSize: Self.reasonFont.pointSize, weight: .regular)
        for label in [title, reason] {
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(.init(1), for: .horizontal)
            label.setContentHuggingPriority(.init(1), for: .horizontal)
        }
        words.setContentCompressionResistancePriority(.required, for: .horizontal)
        words.setContentHuggingPriority(.required, for: .horizontal)
        // The title says all of it.
        for label in [reason, words] { label.setAccessibilityElement(false) }
        let lines = NSStackView(views: [title, reason])
        lines.orientation = .vertical
        lines.alignment = .width
        lines.setHuggingPriority(.init(1), for: .horizontal)
        lines.spacing = 1
        for view in [lines, words] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            lines.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4), lines.centerYAnchor.constraint(equalTo: centerYAnchor),
            lines.trailingAnchor.constraint(equalTo: words.leadingAnchor, constant: -8),
            words.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),
            words.firstBaselineAnchor.constraint(equalTo: title.firstBaselineAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    var isOnAccent = false { didSet { if isOnAccent != oldValue { dress() } } }

    func show(_ item: ContentsItem, reason why: String?, words count: Int?, actions: @escaping () -> [NSAccessibilityCustomAction]) {
        self.actions = actions
        isHeading = if case .zone = item.id { true } else { false }
        isScene = if case .scene = item.id { true } else { false }
        title.font = isHeading ? .systemFont(ofSize: Self.reasonFont.pointSize, weight: .semibold) : Self.titleFont
        title.stringValue = item.title
        title.toolTip = item.title
        reason.stringValue = why ?? ""
        reason.toolTip = why
        reason.isHidden = why == nil
        words.stringValue = count?.formatted() ?? ""
        title.setAccessibilityLabel(isHeading ? item.title : [
            item.title == item.name ? nil : item.name, item.title, why, count.map(WordLine.words),
        ].compactMap { $0 }.joined(separator: ", "))
        dress()
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? { isHeading ? nil : actions() }

    private func dress() {
        let accent: NSColor = SelectionView.usesOwnAccent(effectiveAppearance) ? SelectionView.onAccent : .alternateSelectedControlTextColor
        title.textColor = isOnAccent ? accent : isHeading ? quiet : .labelColor
        reason.textColor = isOnAccent ? accent : quiet
        words.textColor = reason.textColor
    }
}

/// The tint behind the sidebar.
final class TintedView: NSView {
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor(named: "SidebarTint")?.cgColor }
}
