import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

// Naming rows in place, their menu, and dragging them.

extension SidebarController {
    /// The row the author is at. Nil while several are selected: what is about one row isn't about any of them.
    var chosen: ContentsItem? { hasSeveral ? nil : (outline.item(atRow: outline.selectedRow) as? Row)?.item }
    /// The author selected more than one, to say the same of all of them.
    var hasSeveral: Bool { outline.selectedRowIndexes.count > 1 }

    func prepareForEditing() {
        outline.doubleAction = #selector(doubleClicked)
        // Moved in the list, or opened on a page.
        outline.setDraggingSourceOperationMask([.move, .generic], forLocal: true)
        outline.setDraggingSourceOperationMask([], forLocal: false)
        let menu = NSMenu(title: "Row")
        menu.delegate = self
        outline.menu = menu
        outline.canOpenBeside = { [weak self] index in
            guard let self, naming == nil, let row = outline.item(atRow: index) as? Row else { return false }
            return row.item.id.section != nil
        }
        outline.onOpenBeside = { [weak self] index in
            guard let self, let row = outline.item(atRow: index) as? Row else { return }
            onOpenBeside(row.item.id)
        }
        outline.onDelete = { [weak self] in
            guard let self, let chosen else { return NSSound.beep() }
            onDelete(chosen)
        }
    }

    // MARK: Naming

    @objc private func doubleClicked() {
        guard let row = outline.item(atRow: outline.clickedRow) as? Row else { return }
        beginNaming(row.item.id)
    }

    /// Turns the title in the list into a field to type in. Return keeps the new title, Escape the old one.
    func beginNaming(_ id: ContentsItem.ID) {
        guard naming == nil, let row = find(rows, id), row.item.id.section != nil, moves(id) != nil else { return }
        var parent = row.parent
        while let holder = parent {
            if !outline.isItemExpanded(holder) { outline.expandItem(holder) }
            parent = holder.parent
        }
        let index = outline.row(forItem: row)
        guard index >= 0 else { return }
        outline.scrollRowToVisible(index)
        guard let cell = outline.view(atColumn: 0, row: index, makeIfNecessary: true) as? SidebarCell else { return }
        naming = Naming(row: row, cell: cell, startedInList: view.window?.firstResponder === outline)
        cell.beginNaming(self)
    }

    private func endNaming(_ movement: NSTextMovement) {
        guard let naming else { return }
        let title = naming.cell.endNaming(isGivenUp: movement == .cancel)
        self.naming = nil
        if let waiting = waitingContents {
            waitingContents = nil
            show(waiting)
        }
        let item = naming.row.item
        if movement != .cancel, title != (item.hasOwnTitle ? item.title : "") { onName(item, title) }
        // After a click elsewhere the keyboard is already where the author wants it.
        guard [.return, .tab, .backtab, .cancel].contains(movement) else { return }
        // The field is still giving up the keyboard.
        DispatchQueue.main.async { [self] in if naming.startedInList { focus() } else { onLeave() } }
    }
}

extension SidebarController: NSTextFieldDelegate {
    func controlTextDidEndEditing(_ notification: Notification) {
        let movement = (notification.userInfo?[NSText.movementUserInfoKey] as? Int).flatMap(NSTextMovement.init(rawValue:))
        endNaming(movement ?? .other)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard command == #selector(NSResponder.cancelOperation(_:)) else { return false }
        endNaming(.cancel)
        return true
    }
}

// MARK: - The menu of a row

extension SidebarController: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let row = outline.item(atRow: outline.clickedRow) as? Row, row.item.id.section != nil else { return menu.items = [] }
        let index = outline.clickedRow, isOfSeveral = hasSeveral && outline.selectedRowIndexes.contains(index)
        let rows = isOfSeveral ? outline.selectedRowIndexes.compactMap { (outline.item(atRow: $0) as? Row)?.item.id } : [row.item.id]
        let told = tellers(rows.compactMap { if case .section(let id) = $0 { id } else { nil } }) { [weak self] in
            guard let self, outline.numberOfRows > index else { return nil }
            return (outline, outline.rect(ofRow: index))
        }
        menu.items = isOfSeveral ? WritingMenu.severalRows(tellers: told) : WritingMenu.rowCommands(for: row.item.id, labels(), areUsed: usesLabels(), tellers: told)
    }
}

// MARK: - Dragging

extension NSPasteboard.PasteboardType {
    /// Only ever used inside one window, so another app never sees what is dragged.
    static let sidebarRow = NSPasteboard.PasteboardType(Product.clipboardType + ".row")
    /// Words from a page. Only those of this window's own pages are taken.
    static let bookWords = NSPasteboard.PasteboardType(Product.clipboardType)
}

extension SidebarController {
    func outlineView(_ view: NSOutlineView, pasteboardWriterForItem item: Any) -> (any NSPasteboardWriting)? {
        // One row moves at a time.
        guard naming == nil, filter == nil, let row = item as? Row, moves(row.item.id) != nil,
              !hasSeveral || !outline.isRowSelected(outline.row(forItem: row)) else { return nil }
        let writer = NSPasteboardItem()
        writer.setString("", forType: .sidebarRow)
        onCarry(row.item.id, writer)
        return writer
    }

    func outlineView(
        _ view: NSOutlineView, draggingSession: NSDraggingSession, willBeginAt point: NSPoint, forItems items: [Any]
    ) {
        dragging = (items.first as? Row).flatMap { moves($0.item.id) }
        showAgain()
        if let window = view.window {
            // The row hangs beside the pointer, not over the place where it will land.
            let pointer = view.convert(window.convertPoint(fromScreen: point), from: nil)
            draggingSession.enumerateDraggingItems(options: [], for: view, classes: [NSPasteboardItem.self]) { item, _, _ in
                item.draggingFrame.origin = NSPoint(x: pointer.x + 16, y: pointer.y + 12)
            }
        }
        #if DEBUG
        Rehearsal.note("drag began, with \(dragging?.slots.count ?? 0) places to go")
        #endif
    }

    func outlineView(
        _ view: NSOutlineView, validateDrop info: any NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int
    ) -> NSDragOperation {
        if areWordsOver { return showLandingOfWords() ? info.draggingSourceOperationMask.intersection([.move, .generic]) : [] }
        hold(over: view.row(at: view.convert(info.draggingLocation, from: nil)))
        proposed = slot(info, item, index)
        return showLanding() ? .move : []
    }

    /// Words from the page go to one place, wherever over the list they are: the end of Not placed, which comes for them.
    func beginDrop(_ info: any NSDraggingInfo) {
        guard !areWordsOver, naming == nil, filter == nil, takesWords(info) else { return }
        areWordsOver = true
        #if DEBUG
        Rehearsal.note("words came over the list")
        #endif
        showAgain()
    }

    private func showLandingOfWords() -> Bool {
        guard let row = find(rows, .zone(.unplaced)) else { return false }
        outline.setDropItem(row, dropChildIndex: NSOutlineViewDropOnItemIndex)
        landing.shape = shape(at: row, outline.isItemExpanded(row) ? row.children.count : nil)
        return true
    }

    /// The line, or the ring around a row, is drawn exactly where the row will land.
    @discardableResult
    private func showLanding() -> Bool {
        guard let place = proposed.flatMap(place) else {
            landing.shape = nil
            return false
        }
        outline.setDropItem(place.row, dropChildIndex: place.index ?? NSOutlineViewDropOnItemIndex)
        landing.shape = shape(at: place.row, place.index)
        return true
    }

    /// The line of the list where something lands. Without an index the row itself takes it, because it is closed.
    private func place(of slot: Slot) -> (row: Row, index: Int?)? {
        guard let line = dragging?.line(of: slot), let row = find(rows, line.row) else { return nil }
        return (row, outline.isItemExpanded(row) ? line.index : nil)
    }

    /// A closed row opens when something that fits inside is held over it.
    private func hold(over index: Int) {
        let row = index >= 0 ? outline.item(atRow: index) as? Row : nil
        if let held, held.row === row { return }
        letGo()
        guard let row, !row.children.isEmpty, !outline.isItemExpanded(row), dragging?.fits(inside: row.item.id) == true else { return }
        // Long enough to pass over it on the way elsewhere.
        let timer = Timer(timeInterval: 0.6, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.openHeld() } }
        // While something is dragged, only timers in the common modes run.
        RunLoop.main.add(timer, forMode: .common)
        held = (row, timer)
    }

    private func openHeld() {
        guard let row = held?.row else { return }
        letGo()
        #if DEBUG
        Rehearsal.note("a held row opened")
        #endif
        (animates ? outline.animator() : outline).expandItem(row)
        showLanding()
    }

    private func letGo() {
        held?.opening.invalidate()
        held = nil
    }

    /// What is dragged is over something else now.
    func leaveDrop() {
        letGo()
        proposed = nil
        landing.shape = nil
        guard areWordsOver else { return }
        areWordsOver = false
        showAgain()
    }

    func outlineView(
        _ view: NSOutlineView, acceptDrop info: any NSDraggingInfo, item: Any?, childIndex index: Int
    ) -> Bool {
        if areWordsOver {
            // The row comes before the empty Not placed would go, so nothing leaves and comes again.
            defer { leaveDrop() }
            let isTaken = onWords(info)
            #if DEBUG
            Rehearsal.note("words let go of over the list, \(isTaken ? "taken" : "not taken")")
            #endif
            return isTaken
        }
        // Where the line is, and nowhere else.
        guard let slot = proposed, let moves = dragging else { return false }
        #if DEBUG
        Rehearsal.note("dropped at \(slot)")
        #endif
        onMove(moves, slot)
        return true
    }

    func outlineView(
        _ view: NSOutlineView, draggingSession: NSDraggingSession, endedAt point: NSPoint, operation: NSDragOperation
    ) {
        #if DEBUG
        Rehearsal.note("drag ended, operation \(operation.rawValue)")
        #endif
        dragging = nil
        leaveDrop()
        showAgain()
        // Chapters that opened under the pointer close again, and the row the author is at is marked.
        tidy()
        if let marked { mark(marked.section, scene: marked.scene) }
    }

    /// A line above a child of a row, or a ring around the row itself.
    private func shape(at parent: Row, _ index: Int?) -> LandingMark.Shape? {
        let own = outline.row(forItem: parent)
        guard own >= 0 else { return nil }
        func seen(_ rect: NSRect) -> NSRect { landing.convert(rect, from: outline) }
        guard let index else {
            var ring = outline.rect(ofRow: own).insetBy(dx: SidebarRowView.inset, dy: 0)
            // A heading is as high as its letters and begins at the edge. It needs air around it.
            if case .zone = parent.item.id { ring = ring.insetBy(dx: -4, dy: -4) }
            return .ring(seen(ring))
        }
        let y: CGFloat
        if index < parent.children.count {
            y = outline.rect(ofRow: outline.row(forItem: parent.children[index])).minY
        } else {
            // Below the last child and whatever is open inside it.
            var last = parent
            while outline.isItemExpanded(last), let child = last.children.last { last = child }
            y = outline.rect(ofRow: outline.row(forItem: last)).maxY
        }
        let start = outline.start(ofLevel: outline.level(forRow: own) + 1)
        return .line(seen(NSRect(x: start, y: y, width: max(0, outline.bounds.width - 12 - start), height: 0)))
    }

    /// What a proposed drop means, or nil where the row can't go.
    private func slot(_ info: any NSDraggingInfo, _ item: Any?, _ index: Int) -> Slot? {
        guard info.draggingSource as? NSOutlineView === outline, let dragging else { return nil }
        let index = index == NSOutlineViewDropOnItemIndex ? nil : index
        if let row = item as? Row { return dragging.slot(on: row.item.id, at: index) }
        // Above everything is the start of the first group, and below everything the end of the last.
        if let first = rows.first, outline.convert(info.draggingLocation, from: nil).y < 0 { return dragging.slot(on: first.item.id, at: 0) }
        guard let last = rows.prefix(index ?? rows.count).last else { return nil }
        return dragging.slot(on: last.item.id, at: nil)
    }
}

/// Shows where a dragged row will land: a line between two rows, or a ring around the one that takes it.
final class LandingMark: NSView {
    enum Shape: Equatable {
        /// Along the top edge of this rectangle.
        case line(NSRect)
        case ring(NSRect)
    }

    var shape: Shape? { didSet { if shape != oldValue { needsDisplay = true } } }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard let shape else { return }
        // A row scrolled out of sight is behind the toolbar, and its mark belongs there too.
        let top = safeAreaInsets.top
        NSRect(x: 0, y: top, width: bounds.width, height: max(0, bounds.height - top)).clip()
        PageColor.line.setStroke()
        let path: NSBezierPath
        switch shape {
        case .line(let rect):
            // Begins with a small open circle, as lists on the Mac do, so the level can be seen as well.
            path = NSBezierPath(ovalIn: NSRect(x: rect.minX, y: rect.minY - 3, width: 6, height: 6))
            path.move(to: NSPoint(x: rect.minX + 6, y: rect.minY))
            path.line(to: NSPoint(x: rect.maxX, y: rect.minY))
        case .ring(let rect):
            // In the shape of the selection.
            let radius = SidebarRowView.radius - 1
            path = NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: radius, yRadius: radius)
        }
        path.lineWidth = 2
        path.stroke()
    }
}
