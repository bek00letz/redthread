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

    /// - Parameter height: about how high a row is. What it really needs is found out when it is seen.
    init(_ spoken: String, height: CGFloat) {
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
        let menu = NSMenu()
        menu.delegate = self
        table.menu = menu
        scroll.documentView = table
        scroll.contentInsets.bottom = 12
        scroll.translatesAutoresizingMaskIntoConstraints = false
    }

    // MARK: Showing

    /// - Parameter isAnother: these are about something else, so the list begins at its top.
    func show(_ new: [Row], isAnother: Bool = false) {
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
            return table.scroll(.zero)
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
            for row in changed {
                if let view = table.view(atColumn: 0, row: row, makeIfNecessary: false) { _ = cell(new[row], view) }
            }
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
        if row < 0 { row = table.rows(in: seen).location }
        guard rows.indices.contains(row) else { return nil }
        return (rows[row].id, row, table.rect(ofRow: row).minY - scroll.contentView.bounds.minY)
    }

    // MARK: Choosing

    var chosen: Row? { rows.indices.contains(table.selectedRow) ? rows[table.selectedRow] : nil }

    /// Marks a row without going there.
    func choose(_ id: Row.ID?) {
        isMarking = true
        let row = id.flatMap { id in rows.firstIndex { $0.id == id } }
        table.selectRowIndexes(row.map { [$0] } ?? [], byExtendingSelection: false)
        // With the first one comes the heading above it.
        if let row { table.scrollRowToVisible(row == rows.firstIndex(where: canChoose) ? 0 : row) }
        if let row { table.scrollRowToVisible(row) }
        isMarking = false
    }

    var canFocus: Bool { rows.contains(where: canChoose) }

    /// - Returns: false if there is nothing to choose.
    @discardableResult
    func focus() -> Bool {
        guard let first = rows.first(where: canChoose) else { return false }
        if chosen == nil { choose(first.id) }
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

extension NSEvent {
    /// The second click of two would land on whatever the first one brought, before anybody has seen it.
    static var isSecondClick: Bool {
        guard let event = NSApp.currentEvent, [.leftMouseDown, .leftMouseUp].contains(event.type) else { return false }
        return event.clickCount > 1
    }
}

extension NSMenuItem {
    /// An item that knows by itself what to do.
    static func doing(_ title: String, isChosen: Bool = false, _ act: @escaping () -> Void) -> NSMenuItem {
        let act = Act(act), item = NSMenuItem(title: title, action: #selector(Act.run), keyEquivalent: "")
        item.target = act
        // A menu item doesn't keep its target.
        item.representedObject = act
        item.state = isChosen ? .on : .off
        return item
    }

    private final class Act: NSObject {
        private let act: () -> Void
        init(_ act: @escaping () -> Void) { self.act = act }
        @objc func run() { act() }
    }
}
