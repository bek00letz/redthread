import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

// Naming rows in place, their menu, and dragging them.

extension SidebarController {
    /// The row the author is at.
    var chosen: ContentsItem? { (outline.item(atRow: outline.selectedRow) as? Row)?.item }

    func prepareForEditing() {
        outline.doubleAction = #selector(doubleClicked)
        outline.registerForDraggedTypes([.sidebarRow])
        outline.setDraggingSourceOperationMask(.move, forLocal: true)
        outline.setDraggingSourceOperationMask([], forLocal: false)
        let menu = NSMenu(title: "Row")
        menu.delegate = self
        outline.menu = menu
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
        menu.items = WritingMenu.rowCommands(for: row.item.id)
    }
}

// MARK: - Dragging

extension NSPasteboard.PasteboardType {
    /// Only ever used inside one window, so another app never sees what is dragged.
    static let sidebarRow = NSPasteboard.PasteboardType(Product.clipboardType + ".row")
}

extension SidebarController {
    func outlineView(_ view: NSOutlineView, pasteboardWriterForItem item: Any) -> (any NSPasteboardWriting)? {
        guard naming == nil, let row = item as? Row, moves(row.item.id) != nil else { return nil }
        let writer = NSPasteboardItem()
        writer.setString("", forType: .sidebarRow)
        return writer
    }

    func outlineView(
        _ view: NSOutlineView, draggingSession: NSDraggingSession, willBeginAt point: NSPoint, forItems items: [Any]
    ) {
        dragging = (items.first as? Row).flatMap { moves($0.item.id) }
        #if DEBUG
        Rehearsal.note("drag began, with \(dragging?.slots.count ?? 0) places to go")
        #endif
    }

    func outlineView(
        _ view: NSOutlineView, validateDrop info: any NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int
    ) -> NSDragOperation {
        guard let slot = slot(info, item, index), let moves = dragging else { return [] }
        // The line, or the ring around a row, is drawn exactly where the row will land.
        let line = moves.line(of: slot), row = find(rows, line.row)
        let isOpen = row.map { view.isItemExpanded($0) } ?? false
        view.setDropItem(row, dropChildIndex: isOpen ? line.index ?? NSOutlineViewDropOnItemIndex : NSOutlineViewDropOnItemIndex)
        return .move
    }

    func outlineView(
        _ view: NSOutlineView, acceptDrop info: any NSDraggingInfo, item: Any?, childIndex index: Int
    ) -> Bool {
        guard let slot = slot(info, item, index), let moves = dragging else { return false }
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
        // Chapters that opened under the pointer close again, and the row the author is at is marked.
        tidy()
        if let marked { mark(marked.section, scene: marked.scene) }
    }

    /// What a proposed drop means, or nil where the row can't go.
    private func slot(_ info: any NSDraggingInfo, _ item: Any?, _ index: Int) -> Slot? {
        guard info.draggingSource as? NSOutlineView === outline, let dragging else { return nil }
        let index = index == NSOutlineViewDropOnItemIndex ? nil : index
        if let row = item as? Row { return dragging.slot(on: row.item.id, at: index) }
        // Below everything is the end of the last group.
        guard let last = rows.prefix(index ?? rows.count).last else { return nil }
        return dragging.slot(on: last.item.id, at: nil)
    }
}
