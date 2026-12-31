import AppKit

/// The same drag with the pointer at another place.
final class DragElsewhere: NSObject, @MainActor NSDraggingInfo {
    private let real: any NSDraggingInfo
    let draggingLocation: NSPoint

    init(_ real: any NSDraggingInfo, at place: NSPoint) { (self.real, draggingLocation) = (real, place) }

    var draggingDestinationWindow: NSWindow? { real.draggingDestinationWindow }
    var draggingSourceOperationMask: NSDragOperation { real.draggingSourceOperationMask }
    var draggedImageLocation: NSPoint { real.draggedImageLocation }
    var draggedImage: NSImage? { nil }
    var draggingPasteboard: NSPasteboard { real.draggingPasteboard }
    var draggingSource: Any? { real.draggingSource }
    var draggingSequenceNumber: Int { real.draggingSequenceNumber }
    var draggingFormation: NSDraggingFormation {
        get { real.draggingFormation }
        set { real.draggingFormation = newValue }
    }
    var animatesToDestination: Bool {
        get { real.animatesToDestination }
        set { real.animatesToDestination = newValue }
    }
    var numberOfValidItemsForDrop: Int {
        get { real.numberOfValidItemsForDrop }
        set { real.numberOfValidItemsForDrop = newValue }
    }
    var springLoadingHighlight: NSSpringLoadingHighlight { real.springLoadingHighlight }
    func slideDraggedImage(to screenPoint: NSPoint) { real.slideDraggedImage(to: screenPoint) }
    func resetSpringLoading() { real.resetSpringLoading() }
    func enumerateDraggingItems(
        options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any],
        using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) { real.enumerateDraggingItems(options: options, for: view, classes: classes, searchOptions: searchOptions, using: block) }

    // Whatever else AppKit's own lists ask a drag, the real one answers.
    override func responds(to selector: Selector!) -> Bool { super.responds(to: selector) || real.responds(to: selector) }
    override func forwardingTarget(for selector: Selector!) -> Any? { real.responds(to: selector) ? real : super.forwardingTarget(for: selector) }
}
