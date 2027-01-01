import AppKit
import ProjectEditor

/// What is in a row of the library or of the older versions.
protocol ListCell: NSView {
    /// - Parameter isInHand: the row is pointed at or chosen.
    func dress(_ place: RowLook.Place, isInHand: Bool)
}

/// The words that stand for a whole row when it is read out. The other words in it are not spoken, and pressing it does what
/// a click does. The row's own view can't be the one: it would lie over the row, and nothing that points at the row reaches it.
final class RowWords: CutLabel {
    var onPress: () -> Bool = { false }
    /// What else can be done with the row.
    var spokenActions: () -> [NSAccessibilityCustomAction] = { [] }

    override class var cellClass: AnyClass? {
        get { Cell.self }
        set {}
    }

    /// VoiceOver only knows the cell.
    private final class Cell: NSTextFieldCell {
        override func accessibilityPerformPress() -> Bool { (controlView as? RowWords)?.onPress() ?? false }
        override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? { (controlView as? RowWords)?.spokenActions() }
    }
}

/// A list that Escape leaves at any moment.
class LeavableTable: NSTableView {
    override func keyDown(with event: NSEvent) { if !passesOnEscape(event) { super.keyDown(with: event) } }

    /// A right click where there is no row opens nothing.
    override func menu(for event: NSEvent) -> NSMenu? { super.menu(for: event)?.unlessEmpty }
}

/// And one that Return opens.
final class KeyTable: LeavableTable {
    var onReturn: () -> Void = {}, onEscape: () -> Void = {}
    /// What is dragged over it went on.
    var onDragOut: () -> Void = {}

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        super.draggingExited(sender)
        onDragOut()
    }

    /// Whether a digit did something with the chosen row.
    var onDigit: (Int) -> Bool = { _ in false }
    /// Y, N, or Space for the other of the two.
    enum Answer { case yes, no, other }
    /// Whether the chosen row could be answered.
    var onAnswer: (Answer) -> Bool = { _ in false }

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .carriageReturn, .enter, .newline: onReturn()
        default:
            let isPlain = event.modifierFlags.isDisjoint(with: [.command, .option, .control])
            if isPlain, let digit = event.charactersIgnoringModifiers.flatMap({ Int($0) }), onDigit(digit) { return }
            if isPlain, let answer = ["y": Answer.yes, "n": .no, " ": .other][event.charactersIgnoringModifiers?.lowercased() ?? ""], onAnswer(answer) { return }
            super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) { onEscape() }
}

extension NSTableView {
    /// Escape leaves a list also right after a letter. AppKit looks for a row by its letters, and for a moment takes Escape
    /// for the end of that, so the first one did nothing.
    /// - Returns: whether it was Escape, and went where a list sends it that had no letter before.
    func passesOnEscape(_ event: NSEvent) -> Bool {
        guard event.charactersIgnoringModifiers == "\u{1B}" else { return false }
        nextResponder?.keyDown(with: event)
        return true
    }
}

extension NSTableRowView {
    /// Gives the arrow that opens a row the colour that belongs to what it stands on. AppKit only knows light and dark, and
    /// in dark mode its light arrow can't be seen on lavender.
    func dressArrow(_ place: RowLook.Place) {
        let sign = RowLook(.title, place, in: effectiveAppearance).sign
        for case let arrow as NSButton in subviews where arrow.identifier == NSOutlineView.disclosureButtonIdentifier {
            arrow.contentTintColor = place == .chosenWithKeyboard ? sign : nil
        }
    }
}

/// Shows which row is chosen, in the same way as the sidebar, and which one is pointed at.
final class ListRowView: NSTableRowView {
    private let air: CGFloat
    private let selection = SelectionView()
    private var tracking: NSTrackingArea?
    private var isPointedAt = false { didSet { if isPointedAt != oldValue { update() } } }

    /// - Parameter air: above and below what is drawn behind a row, so that the first does not touch what is over the list.
    init(air: CGFloat) {
        self.air = air
        super.init(frame: .zero)
        selection.isHidden = true
        addSubview(selection)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        selection.frame = NSRect(
            x: SidebarRowView.inset, y: air, width: max(0, size.width - SidebarRowView.inset * 2), height: max(0, size.height - air * 2)
        )
    }

    override var selectionHighlightStyle: NSTableView.SelectionHighlightStyle { get { .none } set {} }
    override var isSelected: Bool { didSet { update() } }
    override var isEmphasized: Bool { didSet { update() } }
    override var interiorBackgroundStyle: NSView.BackgroundStyle {
        RowLook(.title, place, in: effectiveAppearance).isStrong ? .emphasized : .normal
    }
    private var place: RowLook.Place { !isSelected || isTargetForDropOperation ? .list : isEmphasized ? .chosenWithKeyboard : .chosen }

    override func didAddSubview(_ view: NSView) {
        super.didAddSubview(view)
        update()
    }

    /// Something dragged is over it, and would be let go onto it.
    override var isTargetForDropOperation: Bool { didSet { if isTargetForDropOperation != oldValue { update() } } }
    /// AppKit's own ring is in its accent colour and around the whole row.
    override func drawDraggingDestinationFeedback(in dirtyRect: NSRect) {}

    private func update() {
        selection.isHidden = !isSelected || isTargetForDropOperation
        selection.place = place
        dressArrow(place)
        for case let cell as any ListCell in subviews { cell.dress(place, isInHand: isSelected || isPointedAt) }
        needsDisplay = true
    }

    override func drawBackground(in rect: NSRect) {
        if isTargetForDropOperation {
            let ring = NSBezierPath(roundedRect: selection.frame.insetBy(dx: 1, dy: 1), xRadius: SidebarRowView.radius - 1, yRadius: SidebarRowView.radius - 1)
            PageColor.line.withAlphaComponent(0.14).setFill()
            PageColor.line.setStroke()
            ring.lineWidth = 2
            ring.fill()
            ring.stroke()
            return
        }
        guard isPointedAt, !isSelected else { return }
        NSColor.labelColor.withAlphaComponent(0.05).setFill()
        NSBezierPath(roundedRect: selection.frame, xRadius: SidebarRowView.radius, yRadius: SidebarRowView.radius).fill()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
        // The list may have moved under a pointer that did not.
        if let window, window.isKeyWindow { isPointedAt = visibleRect.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)) }
    }

    override func mouseEntered(with event: NSEvent) { isPointedAt = true }
    override func mouseExited(with event: NSEvent) { isPointedAt = false }
}
