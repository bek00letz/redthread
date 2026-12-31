import AppKit

/// The frame a list is seen through, and the one place that takes what is dragged over the list.
///
/// When something is let go, AppKit looks which view is under the pointer, and refuses the drop if that is another one than
/// it last asked. While the pointer is held still it doesn't look. So a list may not take drags itself: its end can scroll
/// past the pointer, and whatever is let go then would be lost. The frame stays where it is.
open class DropClip: NSClipView {
    /// Nil while something else stands in the list's place. AppKit goes on telling the list about what is held still over it,
    /// although nobody sees where it would land.
    private var list: NSTableView? { isHiddenOrHasHiddenAncestor ? nil : documentView as? NSTableView }

    /// Takes these for the list, wherever in the frame they are, also before the first row and after the last.
    public func takeDrops(_ types: [NSPasteboard.PasteboardType]) {
        documentView?.unregisterDraggedTypes()
        registerForDraggedTypes(types)
    }

    override open func viewDidHide() {
        super.viewDidHide()
        draggingExited(nil)
    }

    // Only what a list answers. It has no `draggingEnded`, and calling that would end the app.
    override open func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { list?.draggingEntered(sender) ?? [] }
    override open func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation { list?.draggingUpdated(sender) ?? [] }
    override open func draggingExited(_ sender: (any NSDraggingInfo)?) { (documentView as? NSTableView)?.draggingExited(sender) }
    override open func updateDraggingItemsForDrag(_ sender: (any NSDraggingInfo)?) { list?.updateDraggingItemsForDrag(sender) }
    override open func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool { list?.prepareForDragOperation(sender) ?? false }
    override open func performDragOperation(_ sender: any NSDraggingInfo) -> Bool { list?.performDragOperation(sender) ?? false }
    override open func concludeDragOperation(_ sender: (any NSDraggingInfo)?) { list?.concludeDragOperation(sender) }
}
