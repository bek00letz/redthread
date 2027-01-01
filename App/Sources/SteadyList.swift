import AppKit
import ProjectEditor

/// A list that goes on changing while the author uses it. The row they are at stays where it is, the others make room, and
/// rows that only say something else are filled again in place.
final class SteadyList<Row: Hashable & Identifiable>: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
    let table = KeyTable(), scroll = MarginScroll()
    private(set) var rows: [Row] = []
    private var isMarking = false

    /// Gives back the view it was handed, or a new one if that is of another sort.
    var cell: (Row, NSView?) -> NSView = { _, _ in NSView() }
    /// Headings and remarks lead nowhere.
    var canChoose: (Row) -> Bool = { _ in true }
    /// - Parameter isDone: they chose it. Otherwise the arrow keys only passed over it.
    var onGo: (Row, _ isDone: Bool) -> Void = { _, _ in }
    var menuItems: (Row) -> [NSMenuItem] = { _ in [] }
    var name: (Row) -> String? = { _ in nil }
    /// What a row is while it is dragged to another part of the window. Nil if it stays where it is.
    var carried: (Row) -> NSPasteboardItem? = { _ in nil }
    /// What letting go of the first row on the second one would do. Nil if nothing.
    var joining: (Row, Row) -> String? = { _, _ in nil }
    var onJoin: (Row, Row) -> Void = { _, _ in }
    private var dragged: Row?
    /// The row that what is dragged is over, if it can be let go there.
    private var target: Row.ID?
    /// What came while something was dragged. No row moves away under it.
    private var waiting: [Row]?

    /// - Parameters:
    ///   - height: about how high a row is. What it really needs is found out when it is seen.
    ///   - head: what stands above the rows and scrolls with them as one. It says itself how high it is.
    init(_ spoken: String, height: CGFloat, below head: NSView? = nil) {
        super.init()
        let column = NSTableColumn(identifier: .init("Row"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .fullWidth
        table.intercellSpacing = .zero
        table.rowHeight = height
        table.usesAutomaticRowHeights = true
        table.backgroundColor = .clear
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(click)
        table.onReturn = { [weak self] in self?.go(isDone: true) }
        table.setAccessibilityLabel(spoken)
        table.setDraggingSourceOperationMask(.copy, forLocal: true)
        table.setDraggingSourceOperationMask([], forLocal: false)
        let menu = NSMenu()
        menu.delegate = self
        table.menu = menu
        scroll.documentView = head.map { ListSheet($0, table) } ?? table
        scroll.contentInsets.bottom = 12
        scroll.translatesAutoresizingMaskIntoConstraints = false
    }

    // MARK: Showing

    /// - Parameter isAnother: these are about something else, so the list begins at its top.
    func show(_ new: [Row], isAnother: Bool = false) {
        if dragged != nil, !isAnother { return waiting = new }
        guard isAnother || new != rows else { return }
        let old = rows
        rows = new
        isMarking = true
        defer {
            // The keyboard was here before there was anything to choose, or the chosen row is gone. Then the next is one in view.
            if chosen == nil, table.window?.firstResponder === table {
                let seen = Range(table.rows(in: table.visibleRect)) ?? 0..<0
                if !old.isEmpty, !isAnother, let row = seen.first(where: { rows.indices.contains($0) && canChoose(rows[$0]) }) {
                    table.selectRowIndexes([row], byExtendingSelection: false)
                } else { focus() }
            }
            isMarking = false
        }
        guard !old.isEmpty, !isAnother else {
            table.deselectAll(nil)
            table.reloadData()
            scroll.documentView?.scroll(.zero)
            return
        }
        let before = Dictionary(uniqueKeysWithValues: old.map { ($0.id, $0) }), held = held(in: old)
        let index = held.flatMap { held in new.firstIndex { $0.id == held.id } }
        // What moves the row the author is at can't be shown moving, or that row would move with it.
        let isSeen = table.window?.isVisible == true && !Motion.isReduced && held?.index == index
        NSAnimationContext.runAnimationGroup { context in
            Motion.settle(context, isSeen ? 0.28 : 0)
            table.beginUpdates()
            for change in new.map(\.id).difference(from: old.map(\.id)) {
                switch change {
                case .remove(let row, _, _): table.removeRows(at: [row], withAnimation: isSeen ? .effectFade : [])
                case .insert(let row, _, _): table.insertRows(at: [row], withAnimation: isSeen ? [.effectFade, .slideDown] : [])
                }
            }
            table.endUpdates()
            let changed = IndexSet(new.indices.filter { row in before[new[row].id].map { $0 != new[row] } ?? false })
            // A row that looks different now, such as a name that had no need to be said before, gets another view.
            let others = changed.filteredIndexSet { row in
                table.view(atColumn: 0, row: row, makeIfNecessary: false).map { cell(new[row], $0) !== $0 } ?? false
            }
            if !others.isEmpty { table.reloadData(forRowIndexes: others, columnIndexes: [0]) }
            table.noteHeightOfRows(withIndexesChanged: changed)
        }
        guard !isSeen, let held, let index else { return }
        table.layoutSubtreeIfNeeded()
        let clip = scroll.contentView
        let target = NSPoint(x: clip.bounds.minX, y: table.rect(ofRow: index).minY - held.distance)
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: target, size: clip.bounds.size)).origin)
        scroll.reflectScrolledClipView(clip)
    }

    /// Letters of another size.
    func refill() {
        isMarking = true
        let chosen = table.selectedRowIndexes
        table.reloadData()
        table.selectRowIndexes(chosen, byExtendingSelection: false)
        isMarking = false
    }

    /// The row that may not move, and how far it is below the top: the one pointed at, the chosen one, or the first in view.
    private func held(in rows: [Row]) -> (id: Row.ID, index: Int, distance: CGFloat)? {
        let seen = table.visibleRect
        var row = -1
        if let window = table.window, window.isKeyWindow {
            let pointer = table.convert(window.mouseLocationOutsideOfEventStream, from: nil)
            if seen.contains(pointer) { row = table.row(at: pointer) }
        }
        if row < 0, table.selectedRow >= 0, table.rect(ofRow: table.selectedRow).intersects(seen) { row = table.selectedRow }
        // As long as what is above them can be seen, nothing of the rows is at the top, and new ones may push the others down.
        if row < 0, table === scroll.documentView || table.frame.minY <= scroll.contentView.bounds.minY { row = table.rows(in: seen).location }
        guard rows.indices.contains(row) else { return nil }
        return (rows[row].id, row, table.rect(ofRow: row).minY - scroll.contentView.bounds.minY)
    }

    // MARK: Choosing

    var chosen: Row? { rows.indices.contains(table.selectedRow) ? rows[table.selectedRow] : nil }

    /// Marks a row without going there.
    /// - Parameter isSeen: brings it into view.
    func choose(_ id: Row.ID?, isSeen: Bool = true) {
        isMarking = true
        let row = id.flatMap { id in rows.firstIndex { $0.id == id } }
        table.selectRowIndexes(row.map { [$0] } ?? [], byExtendingSelection: false)
        // With the first one comes the heading above it.
        if isSeen, let row { table.scrollRowToVisible(row == rows.firstIndex(where: canChoose) ? 0 : row) }
        if isSeen, let row { table.scrollRowToVisible(row) }
        isMarking = false
    }

    var canFocus: Bool { rows.contains(where: canChoose) }

    /// - Returns: false if there is nothing to choose.
    @discardableResult
    func focus() -> Bool {
        guard let first = rows.first(where: canChoose) else { return false }
        // What is above the rows comes first, and stays in view.
        if chosen == nil { choose(first.id, isSeen: table === scroll.documentView) }
        return table.window?.makeFirstResponder(table) ?? false
    }

    private func go(isDone: Bool) { if let chosen { onGo(chosen, isDone) } }

    @objc private func click() {
        guard rows.indices.contains(table.clickedRow), canChoose(rows[table.clickedRow]), !NSEvent.isSecondClick else { return }
        onGo(rows[table.clickedRow], true)
    }

    // MARK: What AppKit asks

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { canChoose(rows[row]) ? ListRowView(air: 1) : nil }
    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? { cell(rows[row], nil) }
    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { canChoose(rows[row]) }
    func tableView(_ tableView: NSTableView, typeSelectStringFor column: NSTableColumn?, row: Int) -> String? { name(rows[row]) }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? { carried(rows[row]) }

    /// Rows can be let go on one another, wherever `joining` has words for it.
    func takeItsOwnRows() {
        table.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        scroll.takeDrops([.ownRow])
        table.onDragOut = { [weak self] in self?.mark(nil) }
    }

    func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint, forRowIndexes rowIndexes: IndexSet) {
        dragged = rowIndexes.first.flatMap { rows.indices.contains($0) ? rows[$0] : nil }
    }

    func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        dragged = nil
        mark(nil)
        if let waiting { show(waiting) }
        waiting = nil
    }

    private func row(under drag: any NSDraggingInfo) -> (row: Int, words: String)? {
        let row = table.row(at: table.convert(drag.draggingLocation, from: nil))
        guard let dragged, drag.draggingSource as? NSTableView === table, rows.indices.contains(row), let words = joining(dragged, rows[row]) else { return nil }
        return (row, words)
    }

    func tableView(_ tableView: NSTableView, validateDrop info: any NSDraggingInfo, proposedRow: Int, proposedDropOperation: NSTableView.DropOperation) -> NSDragOperation {
        let found = row(under: info)
        mark(found?.row, found?.words)
        guard let found else { return [] }
        table.setDropRow(found.row, dropOperation: .on)
        return .move
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: any NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        guard let dragged, let found = self.row(under: info) else { return false }
        onJoin(dragged, rows[found.row])
        return true
    }

    /// The row says itself what will happen to it.
    private func mark(_ row: Int?, _ words: String? = nil) {
        let new = row.map { rows[$0].id }
        guard new != target else { return }
        func cell(_ id: Row.ID?) -> (any DropCell)? {
            id.flatMap { id in rows.firstIndex { $0.id == id } }.flatMap { table.view(atColumn: 0, row: $0, makeIfNecessary: false) as? any DropCell }
        }
        cell(target)?.announce(nil)
        cell(new)?.announce(words)
        target = new
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        // A click is looked at when the button is let go. The arrow keys only look around.
        if !isMarking, NSApp.currentEvent?.type == .keyDown { go(isDone: false) }
    }

    /// For a right click, and for the keys that open a menu.
    func menuNeedsUpdate(_ menu: NSMenu) {
        let row = table.clickedRow >= 0 ? table.clickedRow : table.selectedRow
        menu.items = rows.indices.contains(row) ? menuItems(rows[row]) : []
    }
}

/// Rows with something above them, as one thing that scrolls.
private final class ListSheet: NSView {
    private let head: NSView, table: NSTableView

    init(_ head: NSView, _ table: NSTableView) {
        (self.head, self.table) = (head, table)
        super.init(frame: .zero)
        autoresizingMask = .width
        head.translatesAutoresizingMaskIntoConstraints = false
        table.autoresizingMask = []
        addSubview(head)
        addSubview(table)
        NSLayoutConstraint.activate([
            head.topAnchor.constraint(equalTo: topAnchor), head.leadingAnchor.constraint(equalTo: leadingAnchor), head.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        // The list finds out how high its rows are as they are seen.
        table.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(tableChanged), name: NSView.frameDidChangeNotification, object: table)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    /// Always as wide as what it is seen through, whatever it was before it got there.
    override func resize(withOldSuperviewSize size: NSSize) {
        super.resize(withOldSuperviewSize: size)
        if let width = superview?.bounds.width, width != frame.width { setFrameSize(NSSize(width: width, height: frame.height)) }
    }

    @objc private func tableChanged() { needsLayout = true }

    override func layout() {
        super.layout()
        let top = head.isHidden ? 0 : head.frame.maxY
        if table.frame.minY != top || table.frame.width != bounds.width {
            table.frame = NSRect(x: 0, y: top, width: bounds.width, height: table.frame.height)
            table.sizeLastColumnToFit()
        }
        if frame.height != table.frame.maxY { setFrameSize(NSSize(width: frame.width, height: table.frame.maxY)) }
    }
}

extension NSPasteboard.PasteboardType {
    /// A row that means something only to the list it is from.
    static let ownRow = Self(Product.clipboardType + ".own-row")
}

/// What is in a row that others can be let go on.
protocol DropCell: NSView {
    /// - Parameter words: what will happen. Nil when what is dragged has gone on.
    func announce(_ words: String?)
}

extension NSEvent {
    /// The second click of two would land on whatever the first one brought, before anybody has seen it.
    static var isSecondClick: Bool {
        guard let event = NSApp.currentEvent, [.leftMouseDown, .leftMouseUp].contains(event.type) else { return false }
        return event.clickCount > 1
    }
}
