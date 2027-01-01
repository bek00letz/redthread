import AppKit
import ProjectModel
import ProjectSession
import ProjectText
import WordFiles

/// The words of one footnote, in a small popover at its number. They are written with the same view as the page, so
/// typing, input methods, bold, languages and the clipboard work alike. Every letter is handed to the project at once,
/// also while a character is still being composed, so nothing depends on how the popover closes.
@MainActor
final class NoteEditor: NSViewController, NSTextViewDelegate, NSMenuItemValidation, WritingViewOwner {
    let note: FootnoteID
    private let session: ProjectSession
    private let section: SectionID
    let clipboard: Clipboard
    let pictures: PictureShelf?
    let look = PageLook(size: 15)
    /// The author is done. True if they said so with the keyboard, and not by clicking somewhere else.
    var onClose: (Bool) -> Void = { _ in }
    var onLeftBehind: (String) -> Void = { _ in }
    private var isLeftByKey = false

    private let storage = NSTextStorage()
    private let layout: NSLayoutManager = PageLayout()
    let page: WritingView
    private let heading = NSTextField(labelWithString: "")
    private let scroll = NSScrollView()
    let panel = SmallPanel()
    /// What the view shows.
    private var shown: [TextBlock] = []
    private var isShowing = false
    private var before = 0..<0
    private var isComposing = false
    /// This view is the one that changes the project, so what is being composed here goes on.
    private var isTaking = false
    /// Where the caret was before a letter that the project refused.
    private var refused: Range<Int>?
    /// Cutting, pasting or moving, while the view does it.
    private var command: String?
    /// What the command puts in comes from outside the book.
    private var isBringing = false

    private static let width: CGFloat = 340, margin: CGFloat = 14
    /// From here on the words scroll.
    static let highest: CGFloat = 260

    init(_ note: FootnoteID, in section: SectionID, _ session: ProjectSession, _ clipboard: Clipboard, _ pictures: PictureShelf?) {
        self.note = note
        self.section = section
        self.session = session
        self.clipboard = clipboard
        self.pictures = pictures
        let container = NSTextContainer(size: NSSize(width: Self.width - Self.margin * 2, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        page = WritingView(frame: NSRect(x: 0, y: 0, width: Self.width - Self.margin * 2, height: 24), textContainer: container)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func loadView() {
        page.owner = self
        page.delegate = self
        page.isVerticallyResizable = true
        page.isHorizontallyResizable = false
        page.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        page.drawsBackground = false
        page.insertionPointColor = PageColor.line
        page.isRichText = true
        page.importsGraphics = false
        page.usesFontPanel = false
        page.usesRuler = false
        page.allowsUndo = false
        page.isEditable = session.isEditable
        page.isAutomaticLinkDetectionEnabled = false
        page.isAutomaticDataDetectionEnabled = false
        page.checks(for: session)
        page.writingToolsBehavior = .none
        page.inlinePredictionType = .no

        heading.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        heading.textColor = .secondaryLabelColor
        scroll.documentView = page
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let all = NSView(frame: NSRect(x: 0, y: 0, width: Self.width, height: 80))
        for view in [heading, scroll] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            all.addSubview(view)
            view.leadingAnchor.constraint(equalTo: all.leadingAnchor, constant: Self.margin).isActive = true
            view.trailingAnchor.constraint(equalTo: all.trailingAnchor, constant: -Self.margin).isActive = true
        }
        NSLayoutConstraint.activate([
            heading.topAnchor.constraint(equalTo: all.topAnchor, constant: 12),
            scroll.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 6),
            scroll.bottomAnchor.constraint(equalTo: all.bottomAnchor, constant: -12),
        ])
        view = all
        session.observe(self) { [weak self] _ in self?.projectDidChange() }
        session.beforeChanges(self) { [weak self] in if self?.isTaking == false { self?.finishComposing() } }
    }

    // MARK: Opening and closing

    /// - Parameter place: where its number is on the page.
    func open(number: Int, at place: NSRect, of area: NSView) {
        loadViewIfNeeded()
        heading.stringValue = "Footnote \(number)"
        page.setAccessibilityLabel("Footnote \(number)")
        fill()
        panel.onClose = { [weak self] in
            guard let self else { return }
            onClose(isLeftByKey)
        }
        panel.open(self, size: fit(), .beside(place, of: area, .maxY))
        takeKeyboard()
        page.setSelectedRange(NSRange(location: max(0, storage.length - 1), length: 0))
    }

    func close() { panel.close() }

    func takeKeyboard() {
        view.window?.makeKey()
        view.window?.makeFirstResponder(page)
    }

    override func cancelOperation(_ sender: Any?) {
        isLeftByKey = true
        close()
    }

    func textView(_ view: NSTextView, doCommandBy command: Selector) -> Bool {
        guard command == #selector(NSResponder.cancelOperation(_:)) else { return false }
        cancelOperation(nil)
        return true
    }

    /// The popover's window would take these for itself.
    @objc func undo(_ sender: Any?) { if !session.undo() { NSSound.beep() } }
    @objc func redo(_ sender: Any?) { if !session.redo() { NSSound.beep() } }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let name: String?
        switch item.action {
        case #selector(undo(_:)):
            name = session.undoName
            item.title = UndoWords.title("Undo", name)
        case #selector(redo(_:)):
            name = session.redoName
            item.title = UndoWords.title("Redo", name)
        default: return true
        }
        return session.isEditable && name != nil
    }

    private func fitHeight() { panel.size = fit() }

    /// Gives the words their width, and says how large the panel has to be for them. Where the Mac shows scroll bars all the
    /// time, long words make room for theirs. It goes again once they fit beside it, so nothing flickers in between.
    func fit() -> NSSize {
        guard let container = page.textContainer else { return view.frame.size }
        func height() -> CGFloat {
            layout.ensureLayout(for: container)
            return layout.usedRect(for: container).height
        }
        var words = height()
        let isLong = words > Self.highest
        let bar = isLong && scroll.scrollerStyle == .legacy ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
        let width = Self.width - Self.margin * 2 - bar
        if container.size.width != width {
            container.size.width = width
            page.setFrameSize(NSSize(width: width, height: page.frame.height))
            words = height()
        }
        let room = isLong ? Self.highest : min(max(words, look.size * 1.6), Self.highest).rounded(.up)
        return NSSize(width: Self.width, height: room + heading.fittingSize.height + 30)
    }

    // MARK: The project and the page

    /// Right behind its number, where Undo leads.
    private var place: ProjectSession.Place? {
        session.project.sections[section]?.footnote(note).map { .init(section: section, range: ($0.position + 1)..<($0.position + 1)) }
    }

    private func attributes(_ header: BlockHeader, _ marks: Marks) -> [NSAttributedString.Key: Any] {
        look.attributes(header, marks, startsScene: false)
    }

    private func render(_ blocks: [TextBlock]) -> NSAttributedString {
        let text = NSMutableAttributedString()
        for block in blocks {
            let start = text.length
            text.append(SectionText.render(block, in: nil, appearance: attributes))
            ShownText.showElements(of: block, in: text, at: start, look)
            HoleLook.pale(block, in: text, at: start)
        }
        return text
    }

    private func fill() {
        guard let content = session.project.sections[section]?.footnote(note)?.note.content else { return }
        finishComposing()
        let caret = page.selectedRange(), fresh = render(content)
        shown = content
        isShowing = true
        // Only what is different, because a view that drags words remembers where the others are.
        let old = storage.string as NSString, new = fresh.string as NSString
        let most = min(old.length, new.length)
        var start = 0, end = 0
        while start < most, old.character(at: start) == new.character(at: start) { start += 1 }
        while end < most - start, old.character(at: old.length - 1 - end) == new.character(at: new.length - 1 - end) { end += 1 }
        storage.replaceCharacters(
            in: NSRange(location: start, length: old.length - start - end),
            with: fresh.attributedSubstring(from: NSRange(location: start, length: new.length - start - end))
        )
        isShowing = false
        page.setSelectedRange(caret)
        dress()
        fitHeight()
    }

    /// Ends what the input method is doing, because the text under it is about to be another one.
    private func finishComposing() {
        isComposing = false
        guard page.hasMarkedText() else { return }
        isShowing = true
        page.finishComposing()
        isShowing = false
        dress()
    }

    private func projectDidChange() {
        guard let content = session.project.sections[section]?.footnote(note)?.note.content else { return close() }
        if content != shown { fill() }
    }

    /// Hands what the view holds to the project.
    private func take(_ name: String, isTyping: Bool) {
        let wasComposing = isComposing
        isComposing = page.hasMarkedText()
        guard let current = session.project.sections[section]?.footnote(note)?.note.content else { return }
        let caret = page.selectedRange().location, note = note, section = section, storage = storage
        // The session joins letters typed one after the other.
        isTaking = true
        defer { isTaking = false }
        let run = isTyping ? ProjectSession.Run(.noting(note), in: section, from: before.upperBound, to: caret, continues: wasComposing) : nil
        do {
            try session.change(name, run: run, at: place, isWriting: isTyping, broughtIn: isBringing && !isTyping) { [self] project, ids in
                // A section of its own for a moment, because that is what reads text.
                let model = ProjectSection(header: SectionHeader(id: SectionID(note.uuid), role: .notes), opening: current)
                let read = SectionText.read(storage, into: model, ids: &ids).section.opening
                shown = read
                try project.setFootnote(note, to: read, in: section)
                return place
            }
            // The input method still marks what it is working on.
            if !isComposing { dress() }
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
        fitHeight()
    }

    private func putCaretBack() {
        guard let refused else { return }
        self.refused = nil
        fill()
        let end = max(0, storage.length - 1), low = min(refused.lowerBound, end)
        page.setSelectedRange(NSRange(location: low, length: min(refused.upperBound, end) - low))
    }

    /// Gives every letter the looks that belong to it. The words are already there.
    private func dress() {
        let fresh = render(shown), caret = page.selectedRange()
        guard fresh.string.utf16.elementsEqual(storage.string.utf16) else {
            isShowing = true
            storage.setAttributedString(fresh)
            isShowing = false
            return page.setSelectedRange(caret)
        }
        storage.beginEditing()
        fresh.enumerateAttributes(in: NSRange(location: 0, length: fresh.length)) { attributes, range, _ in
            storage.setAttributes(attributes, range: range)
        }
        storage.endEditing()
        // The ground of a hole can be on lines whose words are the same.
        page.needsDisplay = true
    }

    // MARK: What the view asks

    func viewWillEdit(_ range: NSRange?) { before = Range(page.selectedRange()) ?? 0..<0 }
    func viewDidEdit() {
        if isShowing { return }
        guard storage.string != shown.reduce(into: "", { $0 += $1.plainText + "\n" }) else {
            // The last step of composing can leave the words as they are, and only take its marks off.
            putCaretBack()
            if isComposing, !page.hasMarkedText() {
                isComposing = false
                dress()
            }
            return
        }
        take(command ?? "Footnote", isTyping: command == nil)
    }

    /// The view makes the change itself, but it is a command and not typing.
    private func run<Result>(_ name: String, broughtIn: Bool = false, _ body: () -> Result) -> Result {
        command = name
        isBringing = broughtIn
        defer {
            command = nil
            isBringing = false
        }
        return body()
    }

    func dragged(_ body: () -> Bool) -> Bool {
        session.drag(at: place) { run(ProjectSession.dragName, body) }
    }

    func insertParagraphBreak() { page.insertText("\n", replacementRange: page.selectedRange()) }

    func paste(from board: NSPasteboard, _ type: NSPasteboard.PasteboardType) -> Bool {
        guard let text = clipboard.read(from: board)?.withoutScenes.arriving(where: session.package.hasPicture) else { return false }
        finishComposing()
        guard let range = Range(page.selectedRange()) else { return false }
        let broughtIn = !clipboard.comesFrom(session.project.id, board)
        if !text.isEmpty {
            do {
                let end = storage.length - range.upperBound
                try session.change(command ?? "Paste", at: place, broughtIn: broughtIn, bringing: text.pictures, removed: text.removed) { [self] project, ids in
                    try project.paste(text.fragment, replacing: range, inNote: note, of: section, ids: &ids)
                    return place
                }
                // The project told this view already, so the words are here.
                page.setSelectedRange(NSRange(location: max(0, storage.length - end), length: 0))
                page.scrollRangeToVisible(page.selectedRange())
            } catch {
                // Nothing happened, and whoever dragged the words here still has them.
                NSSound.beep()
                return false
            }
        }
        if let words = text.report.leftBehind { onLeftBehind(words) }
        return true
    }

    func pastePlain(from board: NSPasteboard) {
        guard let (text, leftBehind) = clipboard.plain(from: board) else { return NSSound.beep() }
        run("Paste", broughtIn: !clipboard.comesFrom(session.project.id, board)) { page.insertText(text, replacementRange: page.selectedRange()) }
        if refused == nil, let leftBehind { onLeftBehind(leftBehind) }
    }

    func write(_ type: NSPasteboard.PasteboardType, to board: NSPasteboard) -> Bool {
        guard let range = Range(page.selectedRange()), !range.isEmpty,
              let fragment = try? session.project.copy(range, inNote: note, of: section) else { return false }
        return clipboard.write(fragment, of: session.project.id, in: session.project.form, as: type, to: board) { try session.packageOfPictures.picture($0) }
    }

    func cutSelection() {
        let board = NSPasteboard.general
        board.clearContents()
        for type in clipboard.written where !write(type, to: board) { return NSSound.beep() }
        run("Cut") { page.insertText("", replacementRange: page.selectedRange()) }
    }

    private func marks(at position: Int) -> Marks {
        guard position >= 0, position < storage.length else { return .none }
        return (storage.attribute(.textMarks, at: position, effectiveRange: nil) as? AttributeBox<Marks>)?.value ?? .none
    }

    /// Changes the marks of the selection. Without one there is nothing to change, and the Mac says so.
    private func mark(_ name: String, _ change: (inout Marks) -> Void) {
        let range = page.selectedRange()
        guard session.isEditable, range.length > 0 else { return NSSound.beep() }
        storage.beginEditing()
        storage.enumerateAttribute(.textMarks, in: range) { value, run, _ in
            var marks = (value as? AttributeBox<Marks>)?.value ?? .none
            change(&marks)
            if marks == .none { storage.removeAttribute(.textMarks, range: run) } else { storage.addAttribute(.textMarks, value: AttributeBox(marks), range: run) }
        }
        storage.endEditing()
        take(name, isTyping: false)
    }

    func toggle(_ style: InlineStyle) {
        let isOn = isOn(style)
        mark(style == .strong ? "Bold" : "Italic") { if isOn { $0.styles.remove(style) } else { $0.styles.insert(style) } }
    }

    func isOn(_ style: InlineStyle) -> Bool {
        let range = page.selectedRange()
        if range.length == 0 { return marks(at: range.location - 1).styles.contains(style) }
        return (range.location..<range.upperBound).allSatisfy { marks(at: $0).styles.contains(style) }
    }

    func setLanguage(_ language: LanguageTag) {
        let own = session.project.language(of: section)
        mark("Language") { $0.language = language == own ? nil : language }
    }

    func state(of language: LanguageTag) -> NSControl.StateValue {
        (marks(at: max(0, page.selectedRange().location - 1)).language ?? session.project.language(of: section)) == language ? .on : .off
    }

    /// A note is ordinary text.
    var takesElements: Bool { false }
    func setElement(_ element: ProjectForm.TextElement) { NSSound.beep() }
    func state(of element: ProjectForm.TextElement) -> NSControl.StateValue { .off }

    func leaveUpwards() {}
    func widthDidChange() {}
    func placeLines() {}
    var areLinesWaiting: Bool { false }
    var isDrawnLater: Bool { false }
    func openNote(at position: Int) -> Bool { false }
    func pressNote(at position: Int) -> Bool { false }
    var sceneStarts: [Int] { [] }
    var sceneGap: CGFloat { 0 }
    var letters: [Range<Int>] { [] }
    var holes: [Range<Int>] { shown.onPage(\.holes) }
    var ordinaryBrackets: [Range<Int>] { shown.onPage(\.ordinaryBrackets) }
    func setHole(_ isHole: Bool, at position: Int) {
        let caret = page.selectedRange()
        page.setSelectedRange(NSRange(location: position, length: 1))
        mark(isHole ? "This is a hole" : "Not a hole") { if isHole { $0.styles.remove(.notAHole) } else { $0.styles.insert(.notAHole) } }
        page.setSelectedRange(caret)
    }

    func textView(_ view: NSTextView, menu: NSMenu, for event: NSEvent, at index: Int) -> NSMenu? {
        let items = page.holeItems(at: index)
        if !items.isEmpty { menu.insertBelowPaste(items) }
        return menu
    }
    var quoteMarks: [ShownText.QuoteMark] { [] }
    var shownMarks: MarkedSection? { nil }

    func pictureArrived() {
        layout.invalidateLayout(forCharacterRange: NSRange(location: 0, length: storage.length), actualCharacterRange: nil)
        fitHeight()
        page.needsDisplay = true
    }
}
