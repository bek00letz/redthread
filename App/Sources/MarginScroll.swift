import AppKit
import ListDrops

/// For every list. What is in it keeps its width whether or not it scrolls. The bar is in the margin beside the rows, also
/// for whoever has it always shown: there AppKit would take its room from the rows, and all of them would jump when a list
/// gets longer.
class MarginScroll: NSScrollView {
    init() {
        super.init(frame: .zero)
        contentView = Clip()
        verticalScroller = Bar()
        verticalScroller?.controlSize = .small
        hasVerticalScroller = true
        autohidesScrollers = true
        drawsBackground = false
        automaticallyAdjustsContentInsets = false
    }

    /// Takes these for the list in it, wherever over the frame they are. Call it when the list is there.
    func takeDrops(_ types: [NSPasteboard.PasteboardType]) { (contentView as? DropClip)?.takeDrops(types) }

    /// Rows on the colour of the page, and not on what is behind the list.
    func standsOnPage() {
        drawsBackground = true
        backgroundColor = .textBackgroundColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Never narrower than the list, not even for a moment, or the rows would be laid out twice.
    private final class Clip: DropClip {
        override func setFrameSize(_ size: NSSize) {
            super.setFrameSize(NSSize(width: superview?.bounds.width ?? size.width, height: size.height))
        }
    }

    /// Only the knob. The groove would cover the edge of a chosen row.
    private final class Bar: NSScroller {
        override class var isCompatibleWithOverlayScrollers: Bool { true }
        override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}
    }
}
