import AppKit
import ProjectModel
import ProjectSession

/// What the author has in their head about a scene, a person or a place, or wrote on the pinboard, as one plain text. It fills
/// the place it is in, so a click anywhere there begins to write.
///
/// Every letter is handed to the project at once, also while a character is still being composed. So there is nothing that
/// could be lost, or land on another scene, when the caret on the page moves on.
@MainActor
public final class JottingEditor: NSViewController, NSTextViewDelegate {
    private let session: ProjectSession
    /// Which note this is. Nil if there is nothing a note could belong to.
    public private(set) var jotting: Jotting?
    /// Whose note this is, if it is one about a scene.
    public var owner: NoteOwner? { if case .head(let owner) = jotting { owner } else { nil } }
    /// The first letter made a new note.
    public var onNew: (Jotting) -> Void = { _ in }
    /// What has to be so before a new note can be there. It is undone with its first letter.
    public var beforeNew: (() throws -> Void)?
    /// What an empty note says about itself. Nil for the usual words.
    public var hint: String? { didSet { if hint != oldValue, isViewLoaded { refresh() } } }
    /// Where the author is on the page, which is where Undo leads back to.
    public var place: () -> ProjectSession.Place? = { nil }
    /// The author is about to write here.
    public var onFocus: () -> Void = {}
    /// Something that was pasted could not come along whole. In words for the author.
    public var onLeftBehind: (String) -> Void = { _ in }
    /// The author is done, and said so with the keyboard.
    public var onLeave: () -> Void = {}
    /// The keyboard went somewhere else.
    public var onKeyboardGone: () -> Void = {}
    /// The words need more room, or less. For a note that is as high as its words, among others in something that scrolls.
    public var onGrow: () -> Void = {}
    /// A key led the caret somewhere else. Whatever the note is in may have to scroll there.
    public var onCaret: () -> Void = {}

    let page: JottingView
    private let scroll = RestingScroll()
    private let margin: NSSize
    /// Letters of a size and colour of their own, for a note that is a thing with a colour, such as one on the pinboard.
    public var ink: (font: NSFont, color: NSColor)? { didSet { if ink?.font != oldValue?.font, isViewLoaded { textSizeChanged() } } }
    /// What the view shows.
    private var shown: ExactString = ""
    private var isShowing = false
    private var isComposing = false
    /// This view is the one that changes the project, so what is being composed here goes on.
    private var isTaking = false
    private var isChanging = false
    private var before = 0..<0
    private var typed = ""
    /// Where the caret was before a letter that the project refused.
    private var refused: Range<Int>?


    /// - Parameters:
    ///   - margin: around the words.
    ///   - ink: for words that don't follow the size of the letters on the page.
    public init(_ session: ProjectSession, clipboard: Clipboard, margin: NSSize = NSSize(width: 20, height: 4), ink: (font: NSFont, color: NSColor)? = nil) {
        self.session = session
        self.margin = margin
        self.ink = ink
        page = JottingView(usingTextLayoutManager: false)
        super.init(nibName: nil, bundle: nil)
        page.words = { [weak self] board in
            guard let (words, leftBehind) = clipboard.plain(from: board) else { return nil }
            return (words, { if let leftBehind, self?.refused == nil { self?.onLeftBehind(leftBehind) } })
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    public override func loadView() {
        page.delegate = self
        page.minSize = .zero
        page.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        page.isVerticallyResizable = true
        page.isHorizontallyResizable = false
        page.autoresizingMask = .width
        page.textContainer?.widthTracksTextView = true
        page.textContainer?.lineFragmentPadding = 0
        page.textContainerInset = margin
        page.drawsBackground = false
        page.insertionPointColor = PageColor.line
        page.textColor = ink?.color ?? .labelColor
        if let ink { page.quietInk = ink.color.withAlphaComponent(0.7) }
        page.isRichText = false
        page.importsGraphics = false
        page.usesFontPanel = false
        page.usesRuler = false
        // The project has the undo, for this as for everything else.
        page.allowsUndo = false
        page.isAutomaticLinkDetectionEnabled = false
        page.isAutomaticDataDetectionEnabled = false
        page.checks(for: session)
        page.writingToolsBehavior = .none
        page.inlinePredictionType = .no
        page.onFocus = { [weak self] in self?.onFocus() }
        page.onKeyboardGone = { [weak self] in self?.onKeyboardGone() }
        page.onCompose = { [weak self] in self?.take() }
        page.onDrag = { [weak self] body in
            guard let self else { return body() }
            return session.drag(at: place(), body)
        }
        scroll.documentView = page
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.automaticallyAdjustsContentInsets = false
        view = scroll
        textSizeChanged()
        refresh()
        session.observe(self) { [weak self] in self?.refresh(after: $0.cause) }
        session.beforeChanges(self) { [weak self] in if self?.isTaking == false { self?.finishComposing() } }
    }

    /// A note is only words. Whatever else is dropped on it, such as a picture, goes to somebody else.
    /// - Parameter other: the view that takes this drag, or nil if it is for the note.
    public func pass(_ types: [NSPasteboard.PasteboardType], to other: @escaping (any NSDraggingInfo) -> NSView?) {
        loadViewIfNeeded()
        page.otherTypes = types
        page.other = other
        page.updateDragTypeRegistration()
    }

    /// The size of the letters on the page. These are smaller, and grow along with it.
    public var textSize: CGFloat = PageLook.usualSize {
        didSet { if textSize != oldValue, isViewLoaded { textSizeChanged() } }
    }

    /// The letters of what is about the book, and not in it.
    public static func font(for textSize: CGFloat) -> NSFont { .systemFont(ofSize: max(13, (textSize * 0.8).rounded())) }

    private func textSizeChanged() {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 3
        page.defaultParagraphStyle = style
        let font = ink?.font ?? Self.font(for: textSize)
        page.font = font
        page.typingAttributes = [.font: font, .paragraphStyle: style, .foregroundColor: ink?.color ?? NSColor.labelColor]
        fill(shown)
    }

    // MARK: Whose note

    /// - Parameter name: the scene, for someone who can't see the heading.
    public func show(_ new: NoteOwner?, named name: String) {
        show(new.map { .head($0) }, spoken: name.isEmpty ? "In my head" : "In my head, \(name)")
    }

    /// - Parameter name: what this is, for someone who can't see it.
    public func show(_ new: Jotting?, spoken name: String) {
        loadViewIfNeeded()
        page.setAccessibilityLabel(name)
        if new == jotting { return refresh() }
        finishComposing()
        jotting = new
        fill(note ?? "")
        page.setSelectedRange(NSRange(location: page.string.utf16.count, length: 0))
        page.scroll(.zero)
        refresh()
    }

    /// The keyboard goes here, after the last word.
    public var placeToType: NSView { page }
    public func focus() { view.window?.makeFirstResponder(page) }

    /// How high the note is with all its words, or with the hint as long as there are none.
    public func height(for width: CGFloat) -> CGFloat {
        loadViewIfNeeded()
        if page.frame.width != width { page.setFrameSize(NSSize(width: width, height: page.frame.height)) }
        guard let layout = page.layoutManager, let container = page.textContainer else { return 0 }
        layout.ensureLayout(for: container)
        let hint = page.string.isEmpty ? page.hintHeight(for: width - margin.width * 2) : 0
        return max(layout.usedRect(for: container).height, hint).rounded(.up) + margin.height * 2
    }

    /// The line the caret is in, in the view of the note.
    public var caret: NSRect {
        guard let window = page.window else { return .zero }
        return view.convert(window.convertFromScreen(page.firstRect(forCharacterRange: page.selectedRange(), actualRange: nil)), from: nil)
    }

    private var note: ExactString? { jotting.flatMap(session.words) }

    /// Shows what the project has, if that is something else, for example after Undo.
    private func refresh(after cause: ProjectSession.Change.Cause = .edit) {
        let note = self.note
        let canWrite = session.isEditable && note != nil
        if page.isEditable != canWrite { page.isEditable = canWrite }
        page.isSelectable = note != nil
        if let hint { page.hint = hint } else if ink != nil { page.hint = "" } else { page.hint = note == nil ? "What you picture for each scene goes here." : session.isEditable ? "What you picture here. It stays out of the book." : "Nothing noted here." }
        // What is being kept at this moment is already shown.
        guard let note, note != shown, !isTaking else { return }
        finishComposing()
        let old = Array(shown.string.utf16), new = Array(note.string.utf16)
        // After Undo the caret goes to the end of what is different, where the author looks for it.
        let same = zip(old.reversed(), new.reversed()).prefix { $0 == $1 }.count
        var caret = max(new.count - same, 0), isAuthorsPlace = false
        // If the words changed from elsewhere, such as a new name everywhere, it stays between the letters it is between.
        if cause == .edit {
            let own = page.selectedRange().upperBound
            if own >= old.count - same { (caret, isAuthorsPlace) = (new.count - (old.count - own), true) }
            else if own <= zip(old, new).prefix(while: { $0 == $1 }).count { (caret, isAuthorsPlace) = (own, true) }
        }
        fill(note)
        page.setSelectedRange(NSRange(location: caret, length: 0))
        if !isAuthorsPlace { page.scrollRangeToVisible(page.selectedRange()) }
    }

    private func fill(_ note: ExactString) {
        isShowing = true
        shown = note
        page.string = note.string
        page.textStorage?.setAttributes(page.typingAttributes, range: NSRange(location: 0, length: page.textStorage?.length ?? 0))
        isShowing = false
        page.needsDisplay = true
        onGrow()
    }

    private func finishComposing() {
        isComposing = false
        guard page.hasMarkedText() else { return }
        isShowing = true
        page.finishComposing()
        isShowing = false
    }

    // MARK: Writing

    public func textView(_ view: NSTextView, shouldChangeTextIn range: NSRange, replacementString text: String?) -> Bool {
        // Other programs end their lines in other ways.
        if let text, text.utf16.contains(13) {
            let clean = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            view.insertText(clean, replacementRange: range)
            return false
        }
        before = Range(view.selectedRange()) ?? 0..<0
        typed = text ?? ""
        isChanging = true
        return true
    }

    /// The author went somewhere else in the note, so the next letter is another undo.
    public func textViewDidChangeSelection(_ notification: Notification) {
        if !isChanging, !isShowing, !page.hasMarkedText() { session.endRun() }
        if !isShowing, NSApp?.currentEvent?.type == .keyDown { onCaret() }
    }

    public func textDidChange(_ notification: Notification) { take() }

    private func take() {
        isChanging = false
        guard !isShowing, let jotting else { return }
        let note = ExactString(page.string), caret = page.selectedRange().upperBound, wasComposing = isComposing
        isComposing = page.hasMarkedText()
        defer { onGrow() }
        guard note != shown else { return putCaretBack() }
        shown = note
        isTaking = true
        defer { isTaking = false }
        do {
            let kept = try session.write(
                note.string, in: jotting, page.command ?? "Note", typed: page.command == nil ? (before.upperBound, caret) : nil,
                continues: wasComposing, isWordEnd: typed.allSatisfy(\.isWhitespace), at: place(), after: beforeNew
            )
            if kept != jotting {
                self.jotting = kept
                onNew(kept)
            }
        } catch {
            // It can't be kept, so it must not look as if it were.
            NSSound.beep()
            let caret = before
            refused = caret
            putCaretBack()
            // AppKit is not done with the letter, and puts the caret behind it.
            refused = caret
            DispatchQueue.main.async { [weak self] in self?.putCaretBack() }
        }
        page.needsDisplay = true
    }

    private func putCaretBack() {
        guard let refused else { return }
        self.refused = nil
        finishComposing()
        fill(note ?? "")
        let end = page.string.utf16.count, low = min(refused.lowerBound, end)
        page.setSelectedRange(NSRange(location: low, length: min(refused.upperBound, end) - low))
    }

    public func textView(_ view: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.cancelOperation(_:)): onLeave()
        // There is only one text here, so Tab goes on to the next thing in the window.
        case #selector(NSResponder.insertTab(_:)): view.window?.selectNextKeyView(view)
        case #selector(NSResponder.insertBacktab(_:)): view.window?.selectPreviousKeyView(view)
        default: return false
        }
        return true
    }
}

/// A plain text view that says what it does with the clipboard, and shows a line while it is empty.
final class JottingView: CheckedView {
    var onFocus: () -> Void = {}
    var onKeyboardGone: () -> Void = {}
    /// AppKit doesn't tell the delegate about a character that is still being composed.
    var onCompose: () -> Void = {}
    var onDrag: (() -> Bool) -> Bool = { $0() }
    /// What there is to paste or to drop, as words, and what to do once they are here.
    var words: (NSPasteboard) -> (words: String, done: () -> Void)? = { _ in nil }
    /// What Undo calls the change that is being made. Nil for typing.
    private(set) var command: String?
    /// Of the hint. On paper with a colour of its own the usual one may be too faint.
    var quietInk = RowLook.quiet
    var hint = "" {
        didSet {
            guard hint != oldValue else { return }
            setAccessibilityPlaceholderValue(hint)
            needsDisplay = true
        }
    }

    private func run<Result>(_ name: String, _ body: () -> Result) -> Result {
        command = name
        defer { command = nil }
        return body()
    }

    override func becomeFirstResponder() -> Bool {
        onFocus()
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        let isGone = super.resignFirstResponder()
        if isGone { onKeyboardGone() }
        return isGone
    }

    override func setMarkedText(_ text: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(text, selectedRange: selectedRange, replacementRange: replacementRange)
        onCompose()
    }

    override func paste(_ sender: Any?) { run("Paste") { super.pasteAsPlainText(sender) } }
    override func pasteAsPlainText(_ sender: Any?) { run("Paste") { super.pasteAsPlainText(sender) } }
    /// Pasting and dropping both end here.
    override func readSelection(from board: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard let (words, done) = words(board) else { return false }
        insertText(words, replacementRange: selectedRange())
        done()
        return true
    }
    override func cut(_ sender: Any?) { run("Cut") { super.cut(sender) } }

    // MARK: What isn't words. AppKit only asks the innermost view, so this one passes it on.

    var otherTypes: [NSPasteboard.PasteboardType] = []
    var other: (any NSDraggingInfo) -> NSView? = { _ in nil }
    override var acceptableDragTypes: [NSPasteboard.PasteboardType] { super.acceptableDragTypes + otherTypes }

    override func draggingEntered(_ info: any NSDraggingInfo) -> NSDragOperation { other(info)?.draggingEntered(info) ?? super.draggingEntered(info) }
    override func draggingUpdated(_ info: any NSDraggingInfo) -> NSDragOperation { other(info)?.draggingUpdated(info) ?? super.draggingUpdated(info) }
    override func draggingExited(_ info: (any NSDraggingInfo)?) {
        if let info, let other = other(info) { other.draggingExited(info) } else { super.draggingExited(info) }
    }
    override func draggingEnded(_ info: any NSDraggingInfo) {
        if let other = other(info) { other.draggingEnded(info) } else { super.draggingEnded(info) }
    }
    override func prepareForDragOperation(_ info: any NSDraggingInfo) -> Bool { other(info)?.prepareForDragOperation(info) ?? super.prepareForDragOperation(info) }
    override func concludeDragOperation(_ info: (any NSDraggingInfo)?) {
        if let info, let other = other(info) { other.concludeDragOperation(info) } else { super.concludeDragOperation(info) }
    }

    override func performDragOperation(_ info: any NSDraggingInfo) -> Bool {
        if let other = other(info) { return other.performDragOperation(info) }
        return onDrag { run(ProjectSession.dragName) { super.performDragOperation(info) } }
    }

    private var hintWords: NSAttributedString {
        var attributes = typingAttributes
        attributes[.foregroundColor] = quietInk
        return NSAttributedString(string: hint, attributes: attributes)
    }

    func hintHeight(for width: CGFloat) -> CGFloat {
        hintWords.boundingRect(with: NSSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading]).height
    }

    override func draw(_ rect: NSRect) {
        super.draw(rect)
        guard string.isEmpty, !hint.isEmpty else { return }
        hintWords.draw(with: NSRect(origin: textContainerOrigin, size: NSSize(width: bounds.width - textContainerInset.width * 2, height: bounds.height)), options: [.usesLineFragmentOrigin])
    }
}

/// Scrolls only what doesn't fit. Otherwise the wheel is for whatever this is in, so a note among others is never in its way.
public final class RestingScroll: NSScrollView {
    public override func scrollWheel(with event: NSEvent) {
        if let high = documentView?.frame.height, high <= contentView.bounds.height + 0.5 { nextResponder?.scrollWheel(with: event) } else { super.scrollWheel(with: event) }
    }
}
