import AppKit

/// A list whose rows can be dragged further than can be seen. It stands in a `DropClip`.
open class DropOutline: NSOutlineView {
    /// Something dragged came to the list, or the list moved under it.
    public var onDragIn: (any NSDraggingInfo) -> Void = { _ in }
    /// What is dragged left the list, or was let go.
    public var onDragOut: () -> Void = {}

    /// Where the list was scrolled to when AppKit last asked what a drop would mean.
    private var placeAsked: NSPoint?
    /// When something dragged was last heard of.
    private var lastHeard: TimeInterval = 0
    /// The time in seconds. Only a test has another.
    var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    private var hasMoved: Bool { enclosingScrollView?.contentView.bounds.origin != placeAsked }

    override open func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        placeAsked = enclosingScrollView?.contentView.bounds.origin
        lastHeard = clock()
        onDragIn(sender)
        return super.draggingEntered(besideRows(sender))
    }

    /// AppKit asks again only when the pointer moves. Held still near an edge, it is the list that moves, and other
    /// rows come under the pointer.
    override open func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        scrollPastTheEdge(sender)
        return hasMoved ? draggingEntered(sender) : super.draggingUpdated(besideRows(sender))
    }

    /// A list asks about nothing that is held further above its first row than a row is high, and refuses it. In the frame
    /// all of that is before the first row, and what is below the last one is after it.
    private func besideRows(_ sender: any NSDraggingInfo) -> any NSDraggingInfo {
        var point = convert(sender.draggingLocation, from: nil)
        let y = min(max(point.y, bounds.minY - 1), bounds.maxY + 1)
        if y == point.y { return sender }
        point.y = y
        return DragElsewhere(sender, at: convert(point, to: nil))
    }

    /// AppKit scrolls after it asked, so a row can be let go over a list that moved on since. It lands where it is held.
    override open func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        if hasMoved, draggingEntered(sender).isEmpty { return false }
        return super.prepareForDragOperation(sender)
    }

    override open func draggingExited(_ sender: (any NSDraggingInfo)?) {
        super.draggingExited(sender)
        onDragOut()
    }

    /// AppKit scrolls a list near the edge of the part that is free, and stops where something lies over it, such as a
    /// toolbar. The list goes on behind that, so there it goes on scrolling. AppKit keeps telling about something held
    /// still, so this needs no clock of its own.
    private func scrollPastTheEdge(_ sender: any NSDraggingInfo) {
        let now = clock(), passed = min(now - lastHeard, 0.1)
        lastHeard = now
        guard let scroll = enclosingScrollView else { return }
        let clip = scroll.contentView, pointer = clip.convert(sender.draggingLocation, from: nil).y, seen = clip.bounds
        let direction: CGFloat = if pointer < seen.minY + scroll.contentInsets.top { -1 }
            else if pointer > seen.maxY - scroll.contentInsets.bottom { 1 } else { 0 }
        guard direction != 0 else { return }
        let there = clip.constrainBoundsRect(seen.offsetBy(dx: 0, dy: direction * Self.speedAtTheEdge * passed)).origin
        guard there != seen.origin else { return }
        clip.scroll(to: there)
        scroll.reflectScrolledClipView(clip)
    }

    /// Points in a second, as fast as AppKit scrolls right at the edge, so that nothing changes in passing it.
    private static let speedAtTheEdge: CGFloat = 640
}
