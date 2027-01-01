import AppKit
import ProjectModel
import ProjectSession

/// What the page asks of its editor. Everything that changes words goes through these.
@MainActor
protocol WritingViewOwner: AnyObject {
    /// The view changed its own text, for example because a letter was typed.
    func viewDidEdit()
    /// - Parameter range: what is about to be replaced, if it is one piece.
    func viewWillEdit(_ range: NSRange?)
    func insertParagraphBreak()
    /// - Returns: false if Tab is an ordinary Tab here.
    func pressTab() -> Bool
    /// Whether the page itself shows what is about to be typed.
    func isShownAlready(_ text: String) -> Bool
    /// A letter was typed, and AppKit is done with it.
    func viewDidType(_ text: String)
    /// A name or a place in grey behind the caret.
    var offered: ShownOffer? { get }
    @discardableResult
    func takeOffer() -> Bool
    func forgetOffer()
    /// What the lines of a script are, for someone who can't see how they stand.
    func spokenLines(in range: NSRange) -> [(Range<Int>, String)]
    func paste(from board: NSPasteboard, _ type: NSPasteboard.PasteboardType) -> Bool
    func pastePlain(from board: NSPasteboard)
    func write(_ type: NSPasteboard.PasteboardType, to board: NSPasteboard) -> Bool
    func cutSelection()
    func toggle(_ style: InlineStyle)
    func isOn(_ style: InlineStyle) -> Bool
    /// Whether a paragraph here can be a heading, a quote and so on.
    var takesElements: Bool { get }
    func setElement(_ element: ProjectForm.TextElement)
    func state(of element: ProjectForm.TextElement) -> NSControl.StateValue
    func setLanguage(_ language: LanguageTag)
    func state(of language: LanguageTag) -> NSControl.StateValue
    func dragged(_ body: () -> Bool) -> Bool
    func leaveUpwards()
    func widthDidChange()
    /// Every line is where it belongs, for someone who looks, points or measures.
    func placeLines()
    var areLinesWaiting: Bool { get }
    /// The words are being exchanged, and whether that has to be drawn is found out right after.
    var isDrawnLater: Bool { get }
    var clipboard: Clipboard { get }
    var sceneStarts: [Int] { get }
    var sceneGap: CGFloat { get }
    /// The letters somebody in the story wrote, each as one range.
    var letters: [Range<Int>] { get }
    /// What the author left open, and brackets they said are none.
    var holes: [Range<Int>] { get }
    var ordinaryBrackets: [Range<Int>] { get }
    /// - Parameter position: of the opening bracket on the page.
    func setHole(_ isHole: Bool, at position: Int)
    var quoteMarks: [ShownText.QuoteMark] { get }
    /// What was cut and added since an older version.
    var shownMarks: MarkedSection? { get }
    var foundMarks: FoundMarks { get }
    /// Where words were found in the title, on the page.
    var foundInTitle: [(frame: NSRect, isCurrent: Bool)] { get }
    var look: PageLook { get }
    var pictures: PictureShelf? { get }
    /// Shows the footnote whose number stands at a position.
    /// - Returns: false if there is none.
    @discardableResult
    func openNote(at position: Int) -> Bool
    /// A click on its number, which also closes it.
    func pressNote(at position: Int) -> Bool
    /// The page is about to have the keyboard.
    /// - Parameter isClick: because the author clicked on it.
    func keyboardComes(isClick: Bool)
    /// What is other than it was while words are tried, and what VoiceOver calls it (`TryingWords.swift`).
    var tintedWords: [Range<Int>] { get }
    var tintedName: String { get }
    var isTrying: Bool { get }
    /// The author goes on with the page, so their own words are there again.
    func endTrying()
}

/// The page. It lets AppKit do what it is good at, which is typing, input methods, dictation, selection and
/// spelling, and hands every change of words to its owner.
class WritingView: CheckedView {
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
        guard window?.firstResponder === self else { return }
        updateInsertionPointStateAndRestartTimer(true)
        inputContext?.invalidateCharacterCoordinates()
    }

    // MARK: Where the lines are

    // A page beside the one being written on can have lines above its view that are not placed yet.
    override func viewWillDraw() {
        owner?.placeLines()
        super.viewWillDraw()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        owner?.placeLines()
        return super.hitTest(point)
    }

    override func characterIndexForInsertion(at point: NSPoint) -> Int {
        owner?.placeLines()
        return super.characterIndexForInsertion(at: point)
    }

    override func scrollRangeToVisible(_ range: NSRange) {
        owner?.placeLines()
        super.scrollRangeToVisible(range)
    }

    override func accessibilityFrame(for range: NSRange) -> NSRect {
        owner?.placeLines()
        return super.accessibilityFrame(for: range)
    }

    override func accessibilityRange(for point: NSPoint) -> NSRange {
        owner?.placeLines()
        return super.accessibilityRange(for: point)
    }

    override func accessibilityVisibleCharacterRange() -> NSRange {
        owner?.placeLines()
        return super.accessibilityVisibleCharacterRange()
    }

    // MARK: Selection

    /// However the keyboard comes here, by a key, a click, a panel that closes or VoiceOver, it comes through this.
    override func becomeFirstResponder() -> Bool {
        owner?.keyboardComes(isClick: isBeingClicked)
        return super.becomeFirstResponder()
    }

    private var isBeingClicked: Bool {
        guard let event = NSApp?.currentEvent, [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type), event.window === window
        else { return false }
        // A panel can lie over the page.
        return window?.contentView?.superview?.hitTest(event.locationInWindow)?.isDescendant(of: self) == true
    }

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

    /// A selection that ends right before the last paragraph is not touched when that paragraph goes. Then it holds the last
    /// line break, and nothing could be typed over it or deleted.
    func keepSelectionInText() {
        if selectedRanges.contains(where: { $0.rangeValue.upperBound > lastPosition }) {
            setSelectedRanges(selectedRanges, affinity: selectionAffinity, stillSelecting: false)
        }
    }

    // MARK: Typing

    override func shouldChangeText(inRanges ranges: [NSValue], replacementStrings strings: [String]?) -> Bool {
        // Whoever changes the text without a key or a click meant a place in words that are only tried.
        if owner?.isTrying == true {
            owner?.endTrying()
            return false
        }
        if let strings, zip(ranges, strings).contains(where: { range, string in
            range.rangeValue.upperBound > lastPosition && (range.rangeValue.length > 0 || !string.isEmpty)
        }) { return false }
        guard super.shouldChangeText(inRanges: ranges, replacementStrings: strings) else { return false }
        if strings != nil { owner?.viewWillEdit(ranges.count == 1 ? ranges[0].rangeValue : nil) }
        return true
    }

    override func didChangeText() {
        super.didChangeText()
        owner?.viewDidEdit()
    }

    // Composing Japanese, or an accent, passes through these. The owner hears about each step.
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        writeOnAfterTrying()
        forgetBracket()
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        owner?.viewDidEdit()
    }

    override func unmarkText() {
        super.unmarkText()
        owner?.viewDidEdit()
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        writeOnAfterTrying()
        forgetBracket()
        let isTyped = !hasMarkedText() && replacementRange.location == NSNotFound
        if isTyped, let text = string as? String, owner?.isShownAlready(text) == true { return }
        super.insertText(string, replacementRange: replacementRange)
        owner?.viewDidEdit()
        if isTyped, let text = string as? String { owner?.viewDidType(text) }
    }

    /// In a script, Tab leads on. A letter that is still being composed keeps it for its input method. Control-Tab leaves
    /// the page, as in every text.
    override func insertTab(_ sender: Any?) {
        if hasMarkedText() || owner?.pressTab() != true { super.insertTab(sender) }
    }

    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        owner?.forgetOffer()
        return true
    }

    /// macOS knows no command for ⇧Return and takes it for Return. Whoever holds Shift wants a new line in the same
    /// paragraph, as in every app for writing. What is still being composed gets the key first.
    override func keyDown(with event: NSEvent) {
        // Escape only leaves, so what was selected stays selected. Whoever opened something around the page hears of it as well.
        if event.charactersIgnoringModifiers == "\u{1B}" { owner?.endTrying() } else { writeOnAfterTrying() }
        let held = event.modifierFlags.intersection([.shift, .control, .option, .command])
        let isReturn = event.specialKey == .carriageReturn || event.specialKey == .enter
        if isReturn, held == .shift, !hasMarkedText() { insertLineBreak(nil) } else { super.keyDown(with: event) }
    }

    /// While a letter is being composed, Escape is about the letter, also where the input method leaves it alone. Otherwise it goes
    /// on to whoever is around the page.
    override func doCommand(by selector: Selector) {
        if selector == #selector(cancelOperation(_:)), hasMarkedText() { return }
        super.doCommand(by: selector)
    }

    /// A letter is meant for the text and not for the words that were asked about, so it comes behind them and replaces nothing.
    private func writeOnAfterTrying() {
        guard let owner, owner.isTrying else { return }
        owner.endTrying()
        setSelectedRange(NSRange(location: selectedRange().upperBound, length: 0))
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        owner?.endTrying()
        return super.menu(for: event)
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        owner?.endTrying()
        return super.draggingEntered(sender)
    }

    override func insertLineBreak(_ sender: Any?) {
        insertText("\u{2028}", replacementRange: NSRange(location: NSNotFound, length: 0))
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

    /// The dragged words were taken by the app, which has already changed the project.
    var isDragDone = false

    override func draggingSession(_ session: NSDraggingSession, endedAt point: NSPoint, operation: NSDragOperation) {
        super.draggingSession(session, endedAt: point, operation: isDragDone ? [] : operation)
        isDragDone = false
    }

    // MARK: Spelling

    override func isLeftAlone(_ range: NSRange) -> Bool {
        owner?.holes.contains { NSRange($0).intersection(range) != nil } == true
    }

    // MARK: Styles

    @objc func toggleBold(_ sender: Any?) { owner?.toggle(.strong) }
    @objc func toggleItalic(_ sender: Any?) { owner?.toggle(.emphasis) }

    @objc func setTextElement(_ sender: Any?) {
        if let element = (sender as? NSMenuItem)?.representedObject as? ProjectForm.TextElement { owner?.setElement(element) }
    }

    @objc func setTextLanguage(_ sender: Any?) {
        if let language = (sender as? NSMenuItem)?.representedObject as? LanguageTag { owner?.setLanguage(language) }
    }

    // AppKit asks a text view about menu items in one way and about everything else in another.
    override func validateMenuItem(_ item: NSMenuItem) -> Bool { validate(item) ?? super.validateMenuItem(item) }
    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        validate(item) ?? super.validateUserInterfaceItem(item)
    }

    private func validate(_ item: any NSValidatedUserInterfaceItem) -> Bool? {
        let menuItem = item as? NSMenuItem, state: NSControl.StateValue?
        switch item.action {
        case #selector(toggleBold(_:)): state = owner?.isOn(.strong) == true ? .on : .off
        case #selector(toggleItalic(_:)): state = owner?.isOn(.emphasis) == true ? .on : .off
        case #selector(setTextElement(_:)):
            state = (menuItem?.representedObject as? ProjectForm.TextElement).flatMap { owner?.state(of: $0) }
        case #selector(setTextLanguage(_:)):
            state = (menuItem?.representedObject as? LanguageTag).flatMap { owner?.state(of: $0) }
        default: return nil
        }
        menuItem?.state = state ?? .off
        return isEditable && (item.action != #selector(setTextElement(_:)) || owner?.takesElements == true)
    }

    // MARK: Footnotes, pictures and what a newer version made

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let isPlain = event.modifierFlags.isDisjoint(with: [.shift, .command, .option, .control])
        if isPlain, isOffer(at: point), owner?.takeOffer() == true { return }
        if isPlain, event.clickCount == 1, let (position, element) = element(at: point), press(element, at: position) { return }
        let hole = isPlain && event.clickCount == 1 ? holeToFill(at: point) : nil
        // This lasts until the button is up, so words can be selected from inside a hole as from anywhere.
        super.mouseDown(with: event)
        offer(hole)
    }

    /// The number of a note is small, so a click close to it counts too.
    func element(at point: NSPoint) -> (position: Int, element: PageElement)? {
        guard let layoutManager, let textContainer, let textStorage else { return nil }
        let glyph = layoutManager.glyphIndex(for: NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y), in: textContainer)
        let nearest = layoutManager.characterIndexForGlyph(at: glyph)
        for position in [nearest, nearest - 1, nearest + 1] where position >= 0 && position < textStorage.length {
            guard let element = textStorage.attribute(.attachment, at: position, effectiveRange: nil) as? PageElement else { continue }
            let isNote = if case .note = element.content { true } else { false }
            if frame(of: position).insetBy(dx: isNote ? -3 : 0, dy: isNote ? -4 : 0).contains(point) { return (position, element) }
        }
        return nil
    }

    /// Where a character is on the page, as high as its line.
    func frame(of position: Int) -> NSRect {
        owner?.placeLines()
        guard let layoutManager, let textContainer else { return .zero }
        let glyphs = layoutManager.glyphRange(forCharacterRange: NSRange(location: position, length: 1), actualCharacterRange: nil)
        return layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
            .offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }

    /// VoiceOver finds each note and picture as a thing of its own, in the order of the text. They are AppKit's: the text it reads
    /// aloud points at the same ones, so there is nothing of ours beside them.
    override func accessibilityChildren() -> [Any]? {
        nameElements()
        return standing(above: true) + (super.accessibilityChildren() ?? []) + standing(above: false)
    }

    /// What only the page knows about them, such as that a picture was removed.
    private func nameElements() {
        guard let textStorage else { return }
        textStorage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: textStorage.length)) { value, _, _ in
            guard let element = value as? PageElement, let cell = element.attachmentCell as? ElementCell else { return }
            var label = element.label
            if case .picture(let picture) = element.content, owner?.pictures?.isRemoved(picture.asset) == true {
                label = "\(ElementCell.removed). \(label)"
            }
            cell.speak(as: label, on: self)
        }
    }

    /// Pressed with VoiceOver.
    func press(_ cell: ElementCell) -> Bool {
        guard let textStorage else { return false }
        var found: (Int, PageElement)?
        textStorage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: textStorage.length)) { value, range, stop in
            guard let element = value as? PageElement, element.attachmentCell === cell else { return }
            found = (range.location, element)
            stop.pointee = true
        }
        return found.map { press($0.1, at: $0.0) } ?? false
    }

    /// A note opens or closes. Anything else is selected, and from then on it can be dragged like selected words.
    /// - Returns: false if it was selected already.
    private func press(_ element: PageElement, at position: Int) -> Bool {
        if case .note = element.content, owner?.pressNote(at: position) == true { return true }
        let place = NSRange(location: position, length: 1)
        guard selectedRange() != place else { return false }
        window?.makeFirstResponder(self)
        setSelectedRange(place)
        return true
    }

    /// Views that stand on the page, such as the title. A text view says nothing about its subviews, so whatever is put on the
    /// page comes through here, and VoiceOver finds it where it stands: before the text, or after it. Words that are only for the
    /// eye say so themselves, with `isSpoken`.
    func put(_ view: NSView, above isAbove: Bool) {
        placed.append((view, isAbove))
        addSubview(view)
    }

    private var placed: [(view: NSView, isAbove: Bool)] = []

    /// Asks the views only how they are drawn, and what has faded away isn't there. Never ask them anything of accessibility here,
    /// such as `isAccessibilityHidden`: a text field doesn't support that, AppKit remembers the question as an error, and then
    /// throws away the whole answer another program is waiting for, with everything in it.
    private func standing(above isAbove: Bool) -> [Any] {
        NSAccessibility.unignoredChildren(from: placed.filter { $0.isAbove == isAbove && !$0.view.isHidden && $0.view.alphaValue > 0 }.map(\.view))
    }

    /// The innermost of these things at a place on the screen. Between them is the page.
    private static func thing(at point: NSPoint, in things: [Any]) -> Any? {
        for case let thing as any NSAccessibilityProtocol in things {
            guard thing.accessibilityFrame().contains(point) else { continue }
            let isGroup = [.group, .radioGroup].contains(thing.accessibilityRole())
            if let found = isGroup ? Self.thing(at: point, in: thing.accessibilityChildren() ?? []) : thing { return found }
        }
        return nil
    }

    override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        // AppKit asks on the main thread, but its declaration doesn't say so.
        nonisolated(unsafe) var thing: Any?
        MainActor.assumeIsolated {
            owner?.placeLines()
            thing = Self.thing(at: point, in: standing(above: true) + standing(above: false))
        }
        return thing ?? super.accessibilityHitTest(point)
    }

    // MARK: Drawing

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let owner, let layoutManager, let textContainer,
              !owner.sceneStarts.isEmpty || !owner.letters.isEmpty || !owner.holes.isEmpty || owner.shownMarks != nil || !owner.foundMarks.isEmpty || !owner.tintedWords.isEmpty
        else { return }
        let visible = characters(in: rect, layoutManager, textContainer)
        drawHoles(owner, visible)
        drawChanges(.added, owner, visible)
        drawTinted(owner, visible)
        drawFound(.behind, owner)
        drawSceneBreaks(owner, visible, layoutManager, textContainer)
        drawLetterEdges(owner, visible, layoutManager)
    }

    func characters(in rect: NSRect, _ layoutManager: NSLayoutManager, _ container: NSTextContainer) -> NSRange {
        let origin = textContainerOrigin
        let glyphs = layoutManager.glyphRange(
            forBoundingRect: rect.offsetBy(dx: -origin.x, dy: -origin.y).insetBy(dx: 0, dy: -(owner?.sceneGap ?? 0)),
            in: container
        )
        return layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
    }

    /// Worked out once for each time the page is drawn, because they are drawn in two parts, behind the words and over them.
    var foundFrames: [Bool: [NSRect]]?

    /// A frame around found words reaches a little past the line that AppKit draws again.
    override func setNeedsDisplay(_ rect: NSRect, avoidAdditionalLayout flag: Bool) {
        if owner?.isDrawnLater == true { return }
        let isFramed = owner?.foundMarks.isEmpty == false && !rect.isInfinite
        super.setNeedsDisplay(isFramed ? rect.insetBy(dx: -4, dy: -3) : rect, avoidAdditionalLayout: flag)
    }

    override func draw(_ rect: NSRect) {
        if let owner, let layoutManager, let textContainer, !owner.foundMarks.isEmpty {
            foundFrames = findFrames(owner, characters(in: rect, layoutManager, textContainer))
        }
        defer { foundFrames = nil }
        // AppKit leaves drawing cut off at the edges of the text, and a frame around the first word reaches past them.
        NSGraphicsContext.saveGraphicsState()
        super.draw(rect)
        NSGraphicsContext.restoreGraphicsState()
        drawOffer()
        // On top, because the colour of a selection may reach past the words.
        guard let owner, let layoutManager, let textContainer, !owner.quoteMarks.isEmpty || owner.shownMarks != nil || !owner.foundMarks.isEmpty else { return }
        let visible = characters(in: rect, layoutManager, textContainer)
        drawChanges(.cut, owner, visible)
        drawFound(.over, owner)
        for mark in owner.quoteMarks where NSLocationInRange(mark.position, visible) {
            owner.look.quoteMark(mark.words, around: mark.kind, isRightToLeft: mark.isRightToLeft)
                .draw(with: NSRect(origin: place(of: mark, owner.look, layoutManager, textContainer).baseline, size: .zero), options: [])
        }
    }

    /// Where a mark of a quote goes: the left end of its baseline, and its width.
    func place(
        of mark: ShownText.QuoteMark, _ look: PageLook, _ layoutManager: NSLayoutManager, _ container: NSTextContainer
    ) -> (baseline: NSPoint, width: CGFloat) {
        let width = look.width(ofQuoteMark: mark.words, around: mark.kind), origin = textContainerOrigin
        let glyph = layoutManager.glyphIndexForCharacter(at: mark.position)
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let point = layoutManager.location(forGlyphAt: glyph)
        // The edges of the column a quote is set in.
        let inset = container.lineFragmentPadding + look.inset(ofMarkAround: mark.kind)
        let left = line.minX + inset, right = line.maxX - inset
        // The mark stands on this side of x if the text runs from left to right, else on the other.
        var x: CGFloat
        switch mark.place {
        case .before: x = mark.isRightToLeft ? right : left - width
        case .after:
            // The line break is always at the end of the line, whichever way its words run. Spaces can lie past the edge.
            x = line.minX + point.x
            x = mark.isRightToLeft ? max(x, left) - width : min(x, right)
        case .beforeNotes:
            if mark.isRightToLeft {
                x = line.minX + point.x - width
            } else {
                // What follows begins behind the room left for the mark, unless it had to go to the next line.
                let next = layoutManager.glyphIndexForCharacter(at: mark.position + 1)
                let isBeside = layoutManager.lineFragmentRect(forGlyphAt: next, effectiveRange: nil) == line
                x = isBeside ? line.minX + layoutManager.location(forGlyphAt: next).x
                    : layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container).maxX
                x -= width
            }
        }
        return (NSPoint(x: origin.x + x, y: origin.y + line.minY + point.y), width)
    }

    /// Between two scenes stand three small dots. They are drawn, not typed, so no one can delete half of one.
    private func drawSceneBreaks(
        _ owner: any WritingViewOwner, _ visible: NSRange, _ layoutManager: NSLayoutManager, _ container: NSTextContainer
    ) {
        let origin = textContainerOrigin
        (effectiveAppearance.isHighContrast ? NSColor.labelColor : NSColor.tertiaryLabelColor).setFill()
        for start in owner.sceneStarts where NSLocationInRange(start, visible) {
            let line = layoutManager.lineFragmentUsedRect(
                forGlyphAt: layoutManager.glyphIndexForCharacter(at: start), effectiveRange: nil
            )
            let y = origin.y + line.minY - owner.sceneGap / 2, x = origin.x + container.size.width / 2
            let size = max(3, (owner.sceneGap / 18).rounded())
            for step in -1...1 {
                let center = x + CGFloat(step) * size * 4
                NSBezierPath(ovalIn: NSRect(x: center - size / 2, y: y - size / 2, width: size, height: size)).fill()
            }
            if let mark = owner.shownMarks?.sceneBreaks[start] {
                let words = ChangeLook.note(mark, owner.look), width = words.size().width
                words.draw(at: NSPoint(x: x - width / 2, y: y + size * 2))
                (effectiveAppearance.isHighContrast ? NSColor.labelColor : NSColor.tertiaryLabelColor).setFill()
            }
        }
    }

    /// A thin line runs down the side of a letter, like the edge of the sheet it is on.
    private func drawLetterEdges(_ owner: any WritingViewOwner, _ visible: NSRange, _ layoutManager: NSLayoutManager) {
        let origin = textContainerOrigin, width = max(1, (owner.sceneGap / 40).rounded())
        (effectiveAppearance.isHighContrast ? NSColor.labelColor : NSColor.tertiaryLabelColor).setFill()
        for letter in owner.letters {
            guard let shown = NSRange(letter).intersection(visible), shown.length > 0 else { continue }
            let first = layoutManager.lineFragmentUsedRect(
                forGlyphAt: layoutManager.glyphIndexForCharacter(at: shown.location), effectiveRange: nil
            )
            let last = layoutManager.lineFragmentUsedRect(
                forGlyphAt: layoutManager.glyphIndexForCharacter(at: shown.upperBound - 1), effectiveRange: nil
            )
            let edge = NSRect(x: origin.x + width, y: origin.y + first.minY, width: width, height: last.maxY - first.minY)
            NSBezierPath(roundedRect: edge, xRadius: width / 2, yRadius: width / 2).fill()
        }
    }

    // MARK: Reading aloud

    /// What was cut and added since an older version, and what was found, is said in words. So is where a scene begins, and what
    /// a line of a script is. A name is read as the name it is, because its capitals are only drawn.
    override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? {
        nameElements()
        let text = super.accessibilityAttributedString(for: range)
        let marks = (owner?.spokenLines(in: range) ?? [])
            + (owner?.shownMarks?.stretches ?? []).map { ($0.range, $0.mark.word) }
            + (owner?.foundMarks.words ?? []).map { ($0.range, $0.isCurrent ? "found, current" : "found") }
            + (owner?.holes ?? []).map { ($0, "hole") }
            + (owner?.tintedWords ?? []).map { ($0, owner?.tintedName ?? "") }
            + [owner?.foundMarks.looked].compactMap { $0.map { ($0, "marked") } }
        guard let text, !marks.isEmpty else { return text }
        let spoken = NSMutableAttributedString(attributedString: text)
        for (place, word) in marks {
            guard let part = NSRange(place).intersection(range), part.length > 0, part.upperBound - range.location <= spoken.length else { continue }
            spoken.addAttribute(.accessibilityAnnotationTextAttribute, value: [[
                NSAccessibility.AnnotationAttributeKey.label: word,
                NSAccessibility.AnnotationAttributeKey.location: NSAccessibilityAnnotationPosition.fullRange.rawValue,
            ] as [NSAccessibility.AnnotationAttributeKey: Any]], range: NSRange(location: part.location - range.location, length: part.length))
        }
        return spoken
    }

    override func setFrameSize(_ size: NSSize) {
        let isNewWidth = size.width != frame.width
        // With lines waiting to be placed, AppKit takes the page for a shorter one, and would scroll it back.
        if !isNewWidth, owner?.areLinesWaiting == true { return }
        super.setFrameSize(size)
        if isNewWidth { owner?.widthDidChange() }
    }
}

extension WritingView: TextStyling {}

extension NSTextView {
    /// Ends what the input method is doing. The letters stay as they are, and the next ones begin anew.
    func finishComposing() {
        guard hasMarkedText() else { return }
        unmarkText()
        inputContext?.discardMarkedText()
    }
}
