import AppKit
import ProjectEditor

/// What is in a row of the library or of the older versions.
protocol ListCell: NSView {
    /// - Parameter isInHand: the row is pointed at or chosen.
    func dress(_ place: RowLook.Place, isInHand: Bool)
}

/// The words that stand for a whole row when it is read out. The other words in it are not spoken, and pressing it does what
/// a click does. The row's own view can't be the one: it would lie over the row, and nothing that points at the row reaches it.
final class RowWords: NSTextField {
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

/// A list that Return opens and Escape leaves.
final class KeyTable: NSTableView {
    var onReturn: () -> Void = {}, onEscape: () -> Void = {}
    /// Whether a digit did something with the chosen row.
    var onDigit: (Int) -> Bool = { _ in false }

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .carriageReturn, .enter, .newline: onReturn()
        default:
            let isPlain = event.modifierFlags.isDisjoint(with: [.command, .option, .control])
            if isPlain, let digit = event.charactersIgnoringModifiers.flatMap({ Int($0) }), onDigit(digit) { return }
            super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) { onEscape() }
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
    private var place: RowLook.Place { !isSelected ? .list : isEmphasized ? .chosenWithKeyboard : .chosen }

    override func didAddSubview(_ view: NSView) {
        super.didAddSubview(view)
        update()
    }

    private func update() {
        selection.isHidden = !isSelected
        selection.place = place
        dressArrow(place)
        for case let cell as any ListCell in subviews { cell.dress(place, isInHand: isSelected || isPointedAt) }
        needsDisplay = true
    }

    override func drawBackground(in rect: NSRect) {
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
