import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

/// The days something was written or brought in, newest first. A day opens to where its words came from, if some were
/// brought in, and to the chapters. A chapter leads to its page.
/// It only shows what `WritingDays` says, and nothing here judges a day.
final class HistoryListController: NSViewController {
    var name: (SectionID) -> String = { _ in "" }
    var canOpen: (SectionID) -> Bool = { _ in false }
    var onOpen: (SectionID) -> Void = { _ in }
    var onBack: () -> Void = {}

    /// One row. An outline knows its rows by identity.
    final class Node {
        enum Kind { case month(CalendarDay), day(WritingDays.Day), sources(String), part(WritingDays.Part) }
        let kind: Kind
        /// Made when the day is opened for the first time.
        private(set) lazy var children: [Node] = if case .day(let day) = kind {
            (day.words.sources.map { [Node(.sources($0))] } ?? []) + day.parts.map { Node(.part($0)) }
        } else { [] }
        init(_ kind: Kind) { self.kind = kind }
        var day: CalendarDay? { if case .day(let day) = kind { day.day } else { nil } }
    }

    let table = HistoryTable()
    private(set) var nodes: [Node] = []
    private var days: WritingDays?
    private var words = DayWords(today: CalendarDay(.now, in: .current))
    private var gone = ""
    private let scroll = NSScrollView(), nothing = NSTextField(wrappingLabelWithString: "")
    private let added = NSTextField(labelWithString: "Added"), deleted = NSTextField(labelWithString: "Deleted")

    // MARK: Building

    override func loadView() {
        let back = FooterButton()
        back.target = self
        back.action = #selector(goBack)
        back.show("Words")
        back.image = NSImage(systemSymbolName: "chevron.backward", accessibilityDescription: nil)
        back.imagePosition = .imageLeading
        back.imageHugsTitle = true
        back.contentTintColor = RowLook.quiet
        back.keyEquivalent = "["
        back.keyEquivalentModifierMask = .command
        back.toolTip = "Back to the word count  ⌘["
        back.setAccessibilityLabel("Back to the word count")
        back.setContentCompressionResistancePriority(.required, for: .horizontal)
        let title = NSTextField(labelWithString: "Writing history")
        title.font = .preferredFont(forTextStyle: .headline)
        title.lineBreakMode = .byTruncatingTail
        title.setContentCompressionResistancePriority(.init(200), for: .horizontal)

        for label in [added, deleted] {
            label.font = .preferredFont(forTextStyle: .subheadline)
            label.textColor = RowLook.quiet
            // Every row says it with its numbers.
            label.isSpoken = false
        }
        let line = NSBox()
        line.boxType = .separator

        let column = NSTableColumn(identifier: .init("Day"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.outlineTableColumn = column
        table.headerView = nil
        table.style = .fullWidth
        table.backgroundColor = .clear
        table.intercellSpacing = .zero
        // Otherwise a long name makes the list wider than the panel.
        table.autoresizesOutlineColumn = false
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.floatsGroupRows = false
        table.autosaveExpandedItems = false
        table.focusRingType = .none
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        table.onKey = { [weak self] in self?.act(on: self?.table.selectedRow ?? -1) ?? false }
        table.setAccessibilityLabel("Writing history")
        table.setAccessibilityIdentifier("WritingHistory")
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets.bottom = Self.air

        nothing.font = .preferredFont(forTextStyle: .callout)
        nothing.textColor = RowLook.quiet
        nothing.alignment = .center
        nothing.isSelectable = false
        nothing.setAccessibilityIdentifier("NothingWritten")

        view = NSView()
        for part in [back, title, added, deleted, line, scroll, nothing] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        // A scroll bar that never hides takes some of the width, from the headings as well.
        let list = scroll.contentView
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: view.topAnchor, constant: 14), title.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            title.leadingAnchor.constraint(greaterThanOrEqualTo: back.trailingAnchor, constant: 8),
            back.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            back.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            added.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 12),
            deleted.firstBaselineAnchor.constraint(equalTo: added.firstBaselineAnchor),
            line.topAnchor.constraint(equalTo: added.bottomAnchor, constant: 6),
            line.leadingAnchor.constraint(equalTo: view.leadingAnchor), line.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: line.bottomAnchor), scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            nothing.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
            nothing.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32),
            nothing.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
        ] + HistoryCell.columns(added, deleted, in: view, until: list.trailingAnchor))
        head = [added, deleted, line]
    }

    private var head: [NSView] = []
    private static let air: CGFloat = 8

    /// As wide as the longest date there is in the author's language, and high enough to open a day of a short history
    /// without scrolling. It stays that size, so nothing moves under the pointer.
    var size: NSSize {
        loadViewIfNeeded()
        let unit = HistoryCell.height
        let name = words.samples.map(HistoryCell.width).max() ?? 0
        let wide = min(max(name + HistoryCell.start + HistoryCell.edge + HistoryCell.column * 2 + 28, unit * 11), unit * 18)
        guard let days, !days.isEmpty else { return NSSize(width: wide, height: unit * 7) }
        let rows = nodes.count + (days.days.lazy.map { $0.parts.count + ($0.words.sources == nil ? 0 : 1) }.max() ?? 0)
        let head = 14 + HistoryCell.line(.headline) + 12 + HistoryCell.line(.subheadline) + 7
        return NSSize(width: wide.rounded(.up), height: (head + min(CGFloat(rows), 13) * unit + Self.air).rounded(.up))
    }

    // MARK: Showing

    func show(_ days: WritingDays, _ words: DayWords, gone: String, nothing: String) {
        loadViewIfNeeded()
        self.nothing.stringValue = nothing
        self.words = words
        self.gone = gone
        let opened = Set(nodes.filter(table.isItemExpanded).compactMap(\.day)), chosen = (table.item(atRow: table.selectedRow) as? Node)?.day
        if days != self.days {
            self.days = days
            nodes = days.months.flatMap { [Node(.month($0.first))] + $0.days.map { Node(.day($0)) } }
            table.reloadData()
            for node in nodes where node.day.map(opened.contains) == true { table.expandItem(node) }
            if let chosen, let node = nodes.first(where: { $0.day == chosen }) {
                table.selectRowIndexes([table.row(forItem: node)], byExtendingSelection: false)
            }
        } else {
            // Another day has begun, or a chapter has another name.
            table.enumerateAvailableRowViews { view, row in
                if let cell = view.view(atColumn: 0) as? HistoryCell, let node = self.table.item(atRow: row) as? Node { self.fill(cell, node) }
            }
        }
        self.nothing.isHidden = !days.isEmpty
        scroll.isHidden = days.isEmpty
        for part in head { part.isHidden = days.isEmpty }
    }

    private func fill(_ cell: HistoryCell, _ node: Node) {
        switch node.kind {
        case .month(let day): cell.show(words.month(of: day), nil, .month)
        case .day(let day): cell.show(words.name(of: day.day), day.words, .day)
        case .sources(let words): cell.show(words, nil, .gone)
        case .part(let part): cell.show(part.section.map(name) ?? gone, part.words, canOpen(node) ? .chapter : .gone)
        }
        cell.onPress = { [weak self, weak cell] in
            guard let self, let cell else { return false }
            return act(on: table.row(for: cell))
        }
    }

    // MARK: What the author does

    @objc private func goBack() { onBack() }
    @objc private func clicked() { _ = act(on: table.clickedRow) }

    private func canOpen(_ node: Node) -> Bool {
        if case .part(let part) = node.kind { part.section.map(canOpen) ?? false } else { false }
    }

    /// Opens or closes a day, or goes to a chapter.
    private func act(on row: Int) -> Bool {
        guard let node = table.item(atRow: row) as? Node else { return false }
        switch node.kind {
        case .month, .sources: return false
        case .day:
            let isOpen = table.isItemExpanded(node)
            guard view.window?.isVisible == true, !Motion.isReduced else {
                isOpen ? table.collapseItem(node) : table.expandItem(node)
                return true
            }
            NSAnimationContext.runAnimationGroup { context in
                Motion.settle(context, 0.25)
                isOpen ? table.animator().collapseItem(node) : table.animator().expandItem(node)
            }
        case .part(let part):
            guard canOpen(node), let section = part.section else { return false }
            onOpen(section)
        }
        return true
    }
}

extension HistoryListController: NSOutlineViewDataSource, NSOutlineViewDelegate {
    private func children(_ item: Any?) -> [Node] { (item as? Node)?.children ?? (item == nil ? nodes : []) }

    func outlineView(_ view: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int { children(item).count }
    func outlineView(_ view: NSOutlineView, child index: Int, ofItem item: Any?) -> Any { children(item)[index] }
    func outlineView(_ view: NSOutlineView, isItemExpandable item: Any) -> Bool { (item as? Node)?.day != nil }
    /// The same for every row, so that ten years are there at once and the scroll bar tells the truth.
    func outlineView(_ view: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat { HistoryCell.height }
    func outlineView(_ view: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? { ListRowView(air: 1) }
    func outlineView(_ view: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        (item as? Node).map { $0.day != nil || canOpen($0) } ?? false
    }

    func outlineView(_ view: NSOutlineView, viewFor column: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? Node else { return nil }
        let cell = view.makeView(withIdentifier: HistoryCell.id, owner: nil) as? HistoryCell ?? HistoryCell()
        fill(cell, node)
        return cell
    }

    func outlineView(_ view: NSOutlineView, typeSelectStringFor column: NSTableColumn?, item: Any) -> String? {
        guard let node = item as? Node else { return nil }
        return switch node.kind {
        case .month, .sources: nil
        case .day(let day): words.name(of: day.day)
        case .part(let part): part.section.map(name) ?? gone
        }
    }
}

/// The list, in which Return and Space do what a click does.
final class HistoryTable: NSOutlineView {
    var onKey: () -> Bool = { false }

    private func placed(_ x: CGFloat, _ width: CGFloat) -> CGFloat {
        userInterfaceLayoutDirection == .rightToLeft ? bounds.width - x - width : x
    }

    /// A cell reaches to the other side, so that the numbers of a day and its chapters stand in the same columns.
    override func frameOfCell(atColumn column: Int, row: Int) -> NSRect {
        var frame = super.frameOfCell(atColumn: column, row: row)
        let start = HistoryCell.start + CGFloat(max(0, level(forRow: row))) * 14
        frame.size.width = max(0, bounds.width - start)
        frame.origin.x = placed(start, frame.width)
        return frame
    }

    /// The arrow stands on what marks a row.
    override func frameOfOutlineCell(atRow row: Int) -> NSRect {
        var frame = super.frameOfOutlineCell(atRow: row)
        if !frame.isEmpty { frame.origin.x = placed(SidebarRowView.inset + 3, frame.width) }
        return frame
    }

    override func keyDown(with event: NSEvent) {
        let isPlain = event.modifierFlags.isDisjoint(with: [.command, .control, .option])
        if isPlain, ["\r", "\u{3}", " "].contains(event.charactersIgnoringModifiers), onKey() { return }
        super.keyDown(with: event)
    }
}

/// A month, a day or a chapter, with how much was added and deleted. The two stand side by side and are never set
/// against each other.
final class HistoryCell: NSTableCellView, ListCell {
    enum Kind { case month, day, chapter, gone }

    static let id = NSUserInterfaceItemIdentifier("History")
    private static let font = NSFont.preferredFont(forTextStyle: .body)
    private static let digits = NSFont.monospacedDigitSystemFont(ofSize: font.pointSize, weight: .regular)
    static func line(_ style: NSFont.TextStyle) -> CGFloat { NSLayoutManager().defaultLineHeight(for: .preferredFont(forTextStyle: style)) }
    static func width(of words: String) -> CGFloat { NSAttributedString(string: words, attributes: [.font: font]).size().width.rounded(.up) }
    static let height = ((line(.body) + 12) / 4).rounded(.up) * 4
    /// Where a day's name begins, after the arrow, and what is left free at the other side.
    static let start: CGFloat = 30, edge: CGFloat = 20
    /// Room for a number, whatever the numerals and the words above them.
    static let column = widest + 16
    private static let widest = max(width(of: 88_888.formatted()), width(of: "Added"), width(of: "Deleted"))

    /// The two columns. Numbers end at their right in every language, also where the columns are at the left of a row.
    static func columns(_ added: NSView, _ deleted: NSView, in view: NSView, until end: NSLayoutXAxisAnchor) -> [NSLayoutConstraint] {
        zip([added, deleted], [edge + column, edge]).flatMap { part, distance in
            let room = NSLayoutGuide()
            view.addLayoutGuide(room)
            return [
                room.trailingAnchor.constraint(equalTo: end, constant: -distance), room.widthAnchor.constraint(equalToConstant: widest),
                part.rightAnchor.constraint(equalTo: room.rightAnchor),
            ]
        }
    }

    private let name = RowWords(labelWithString: "")
    private let added = NSTextField(labelWithString: ""), deleted = NSTextField(labelWithString: "")
    private var kind = Kind.day
    private var place = RowLook.Place.list { didSet { if place != oldValue { dress() } } }
    var onPress: () -> Bool {
        get { name.onPress }
        set { name.onPress = newValue }
    }

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        name.lineBreakMode = .byTruncatingTail
        name.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        for number in [added, deleted] {
            number.font = Self.digits
            number.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        for label in [name, added, deleted] {
            label.translatesAutoresizingMaskIntoConstraints = false
            // The name says all of it at once.
            label.isSpoken = label === name
            addSubview(label)
        }
        NSLayoutConstraint.activate([
            name.leadingAnchor.constraint(equalTo: leadingAnchor), name.centerYAnchor.constraint(equalTo: centerYAnchor),
            name.trailingAnchor.constraint(lessThanOrEqualTo: added.leadingAnchor, constant: -8),
            added.firstBaselineAnchor.constraint(equalTo: name.firstBaselineAnchor),
            deleted.firstBaselineAnchor.constraint(equalTo: name.firstBaselineAnchor),
        ] + Self.columns(added, deleted, in: self, until: trailingAnchor))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ name: String, _ words: WordChange?, _ kind: Kind) {
        self.kind = kind
        self.name.stringValue = name
        self.name.toolTip = name
        self.name.font = kind == .month ? .systemFont(ofSize: NSFont.preferredFont(forTextStyle: .subheadline).pointSize, weight: .semibold) : Self.font
        // A day on which nothing was deleted says nothing about it, and the other way round.
        added.stringValue = words.flatMap { $0.new == 0 ? nil : $0.new.formatted() } ?? ""
        deleted.stringValue = words.flatMap { $0.removed == 0 ? nil : $0.removed.formatted() } ?? ""
        self.name.setAccessibilityLabel([name, words?.spoken].compactMap { $0 }.joined(separator: ", "))
        dress()
    }

    func dress(_ place: RowLook.Place, isInHand: Bool) { self.place = place }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        dress()
    }

    private func dress() {
        let look = RowLook(kind == .month ? .heading : kind == .day ? .title : .scene, place, in: effectiveAppearance)
        for label in [name, added, deleted] { label.textColor = look.words }
    }
}
