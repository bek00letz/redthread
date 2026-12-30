import AppKit
import ProjectModel

/// What the page asks of its editor. Everything that changes words goes through these.
@MainActor
protocol WritingViewOwner: AnyObject {
    /// The view changed its own text, for example because a letter was typed.
    func viewDidEdit()
    func viewWillEdit()
    func insertParagraphBreak()
    func paste(from board: NSPasteboard, _ type: NSPasteboard.PasteboardType) -> Bool
    func pastePlain(from board: NSPasteboard)
    func write(_ type: NSPasteboard.PasteboardType, to board: NSPasteboard) -> Bool
    func cutSelection()
    func toggle(_ style: InlineStyle)
    func isOn(_ style: InlineStyle) -> Bool
    func dragged(_ body: () -> Bool) -> Bool
    func leaveUpwards()
    func widthDidChange()
    var clipboard: Clipboard { get }
    var sceneStarts: [Int] { get }
    var sceneGap: CGFloat { get }
}

/// The page. It lets AppKit do what it is good at, which is typing, input methods, dictation, selection and
/// spelling, and hands every change of words to its owner.
final class WritingView: NSTextView {
    weak var owner: (any WritingViewOwner)?

    /// The space above the text, where the title stands.
    var topMargin: CGFloat = 0 { didSet { if topMargin != oldValue { invalidateTextContainerOrigin() } } }
    var sideMargin: CGFloat = 0 { didSet { if sideMargin != oldValue { invalidateTextContainerOrigin() } } }

    override var textContainerOrigin: NSPoint { NSPoint(x: sideMargin, y: topMargin) }

    /// The last line break belongs to the last paragraph. Nothing can stand after it.
    private var lastPosition: Int { max(0, (textStorage?.length ?? 1) - 1) }

    /// AppKit moves the caret when the selection or the text changes, but not when the whole column moves.
    /// Without this it stays behind, and so does the window of an input method.
    func textDidMove() {
        updateInsertionPointStateAndRestartTimer(true)
        inputContext?.invalidateCharacterCoordinates()
    }

    // MARK: Selection

    override func setSelectedRanges(
        _ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool
    ) {
        let last = lastPosition
        let clamped = ranges.map { value -> NSValue in
            let low = min(value.rangeValue.location, last), high = min(value.rangeValue.upperBound, last)
            return NSValue(range: NSRange(location: low, length: max(0, high - low)))
        }
        super.setSelectedRanges(clamped, affinity: affinity, stillSelecting: stillSelecting)
    }

    // MARK: Typing

    override func shouldChangeText(inRanges ranges: [NSValue], replacementStrings strings: [String]?) -> Bool {
        if let strings, zip(ranges, strings).contains(where: { range, string in
            range.rangeValue.upperBound > lastPosition && (range.rangeValue.length > 0 || !string.isEmpty)
        }) { return false }
        guard super.shouldChangeText(inRanges: ranges, replacementStrings: strings) else { return false }
        if strings != nil { owner?.viewWillEdit() }
        return true
    }

    override func didChangeText() {
        super.didChangeText()
        owner?.viewDidEdit()
    }

    // Composing Japanese, or an accent, passes through these. The owner hears about each step.
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        owner?.viewDidEdit()
    }

    override func unmarkText() {
        super.unmarkText()
        owner?.viewDidEdit()
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        super.insertText(string, replacementRange: replacementRange)
        owner?.viewDidEdit()
    }

    override func insertNewline(_ sender: Any?) { owner?.insertParagraphBreak() }
    override func insertNewlineIgnoringFieldEditor(_ sender: Any?) { owner?.insertParagraphBreak() }
    override func insertParagraphSeparator(_ sender: Any?) { owner?.insertParagraphBreak() }

    override func moveUp(_ sender: Any?) {
        let before = selectedRange()
        super.moveUp(sender)
        // From the first line, up leads to the title.
        if before.length == 0, selectedRange().location == 0, isInFirstLine(before.location) { owner?.leaveUpwards() }
    }

    private func isInFirstLine(_ position: Int) -> Bool {
        guard let layoutManager, layoutManager.numberOfGlyphs > 0 else { return true }
        var line = NSRange()
        layoutManager.lineFragmentRect(forGlyphAt: 0, effectiveRange: &line)
        return position < line.upperBound
    }

    // MARK: Clipboard and dragging

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] {
        selectedRange().length > 0 ? owner?.clipboard.written ?? [] : []
    }

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        isEditable ? owner?.clipboard.readable ?? [] : []
    }

    override func writeSelection(to board: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        owner?.write(type, to: board) ?? false
    }

    override func readSelection(from board: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        owner?.paste(from: board, type) ?? false
    }

    override func cut(_ sender: Any?) {
        if selectedRange().length > 0 { owner?.cutSelection() } else { NSSound.beep() }
    }

    override func pasteAsPlainText(_ sender: Any?) { owner?.pastePlain(from: .general) }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let drop = { super.performDragOperation(sender) }
        return owner?.dragged(drop) ?? drop()
    }

    // MARK: Styles

    @objc func toggleBold(_ sender: Any?) { owner?.toggle(.strong) }
    @objc func toggleItalic(_ sender: Any?) { owner?.toggle(.emphasis) }

    // AppKit asks a text view about menu items in one way and about everything else in another.
    override func validateMenuItem(_ item: NSMenuItem) -> Bool { validate(item) ?? super.validateMenuItem(item) }
    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        validate(item) ?? super.validateUserInterfaceItem(item)
    }

    private func validate(_ item: any NSValidatedUserInterfaceItem) -> Bool? {
        let style: InlineStyle? = switch item.action {
        case #selector(toggleBold(_:)): .strong
        case #selector(toggleItalic(_:)): .emphasis
        default: nil
        }
        guard let style else { return nil }
        (item as? NSMenuItem)?.state = owner?.isOn(style) == true ? .on : .off
        return isEditable
    }

    // MARK: Drawing

    /// Between two scenes stand three small dots. They are drawn, not typed, so no one can delete half of one.
    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let owner, let layoutManager, let textContainer, !owner.sceneStarts.isEmpty else { return }
        let origin = textContainerOrigin
        let glyphs = layoutManager.glyphRange(
            forBoundingRect: rect.offsetBy(dx: -origin.x, dy: -origin.y).insetBy(dx: 0, dy: -owner.sceneGap),
            in: textContainer
        )
        let visible = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let isHighContrast = effectiveAppearance.isHighContrast
        (isHighContrast ? NSColor.labelColor : NSColor.tertiaryLabelColor).setFill()
        for start in owner.sceneStarts where NSLocationInRange(start, visible) {
            let line = layoutManager.lineFragmentUsedRect(
                forGlyphAt: layoutManager.glyphIndexForCharacter(at: start), effectiveRange: nil
            )
            let y = origin.y + line.minY - owner.sceneGap / 2, x = origin.x + textContainer.size.width / 2
            let size = max(3, (owner.sceneGap / 18).rounded())
            for step in -1...1 {
                let center = x + CGFloat(step) * size * 4
                NSBezierPath(ovalIn: NSRect(x: center - size / 2, y: y - size / 2, width: size, height: size)).fill()
            }
        }
    }

    override func setFrameSize(_ size: NSSize) {
        let isNewWidth = size.width != frame.width
        super.setFrameSize(size)
        if isNewWidth { owner?.widthDidChange() }
    }
}

/// The style commands, for a menu that knows nothing of the page.
@MainActor @objc public protocol TextStyling {
    func toggleBold(_ sender: Any?)
    func toggleItalic(_ sender: Any?)
}

extension WritingView: TextStyling {}
