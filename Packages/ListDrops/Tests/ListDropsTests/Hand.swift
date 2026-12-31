import AppKit
@testable import ListDrops

/// Stands in for AppKit while something is dragged, without a window and without a mouse. It does what AppKit does, in
/// AppKit's order:
///
/// - The pointer moves: it looks which view that takes such things is there. A new one is entered after the old one is left.
/// - The pointer is still: it tells the same view again, and doesn't look.
/// - It is let go: it looks once more. Another view than the last means that the drop is refused.
@MainActor
final class Hand: NSObject, @MainActor NSDraggingInfo {
    let root: NSView, types: Set<NSPasteboard.PasteboardType>
    private(set) var target: NSView?
    private var operation: NSDragOperation = []

    init(over root: NSView, holding types: Set<NSPasteboard.PasteboardType>, from source: Any?) {
        (self.root, self.types, draggingSource) = (root, types, source)
    }

    func move(to point: NSPoint) {
        draggingLocation = point
        let new = Self.taker(of: types, at: point, in: root)
        if new !== target {
            target?.draggingExited(self)
            target = new
            operation = new?.draggingEntered(self) ?? []
        }
        stay()
    }

    func stay() { operation = target?.draggingUpdated(self) ?? [] }

    /// Whether what was held was taken.
    func letGo() -> Bool {
        let last = target
        target = nil
        guard let last, Self.taker(of: types, at: draggingLocation, in: root) === last, !operation.isEmpty else {
            last?.draggingExited(self)
            return false
        }
        guard last.prepareForDragOperation(self), last.performDragOperation(self) else { return false }
        last.concludeDragOperation(self)
        return true
    }

    private static func taker(of types: Set<NSPasteboard.PasteboardType>, at point: NSPoint, in view: NSView) -> NSView? {
        guard !view.isHidden, view.bounds.contains(view.convert(point, from: nil)) else { return nil }
        for inner in view.subviews.reversed() { if let found = taker(of: types, at: point, in: inner) { return found } }
        return types.isDisjoint(with: view.registeredDraggedTypes) ? nil : view
    }

    // MARK: What the list asks

    var draggingLocation = NSPoint.zero
    let draggingSource: Any?
    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .move }
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    let draggingPasteboard = NSPasteboard.withUniqueName()
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(
        options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any],
        using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}
}

/// A long list behind a toolbar and a line of words, as in the sidebar.
@MainActor
final class LongList: NSObject, NSOutlineViewDataSource {
    static let row = NSPasteboard.PasteboardType("test.row")
    nonisolated static let size = NSSize(width: 240, height: 700), top: CGFloat = 60, bottom: CGFloat = 44, height: CGFloat = 32

    let root = NSView(frame: NSRect(origin: .zero, size: size)), scroll = NSScrollView(), list = DropOutline(), clip = DropClip()
    private let rows: [NSNumber]
    /// Where the list was told a row would land, and where one did.
    private(set) var proposed: Int?, landed: Int?
    var time = 0.0

    init(rows count: Int = 60) {
        rows = (0..<count).map { NSNumber(value: $0) }
        super.init()
        let column = NSTableColumn(identifier: .init("Row"))
        list.addTableColumn(column)
        list.outlineTableColumn = column
        list.headerView = nil
        list.style = .plain
        list.rowHeight = Self.height
        list.intercellSpacing = .zero
        list.dataSource = self
        list.clock = { [unowned self] in time }
        list.onDragOut = { [unowned self] in proposed = nil }
        scroll.frame = root.bounds
        scroll.contentView = clip
        scroll.documentView = list
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: Self.top, left: 0, bottom: Self.bottom, right: 0)
        root.addSubview(scroll)
        clip.takeDrops([Self.row])
        list.reloadData()
        root.layoutSubtreeIfNeeded()
        scroll(to: -Self.top)
    }

    var first: CGFloat { -Self.top }
    var last: CGFloat { list.frame.height + Self.bottom - clip.bounds.height }
    var place: CGFloat { clip.bounds.minY }

    func scroll(to y: CGFloat) {
        clip.scroll(to: NSPoint(x: 0, y: min(max(y, first), last)))
        scroll.reflectScrolledClipView(clip)
    }

    /// The gap between two rows that is nearest to the pointer.
    func gap(at point: NSPoint) -> Int {
        min(max(Int((list.convert(point, from: nil).y / Self.height).rounded()), 0), rows.count)
    }

    func hand() -> Hand { Hand(over: root, holding: [Self.row], from: list) }

    func outlineView(_ view: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int { item == nil ? rows.count : 0 }
    func outlineView(_ view: NSOutlineView, child index: Int, ofItem item: Any?) -> Any { rows[index] }
    func outlineView(_ view: NSOutlineView, isItemExpandable item: Any) -> Bool { false }

    func outlineView(
        _ view: NSOutlineView, validateDrop info: any NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int
    ) -> NSDragOperation {
        proposed = gap(at: info.draggingLocation)
        view.setDropItem(nil, dropChildIndex: proposed!)
        return .move
    }

    func outlineView(_ view: NSOutlineView, acceptDrop info: any NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
        guard proposed == index else { return false }
        landed = proposed
        return true
    }
}
