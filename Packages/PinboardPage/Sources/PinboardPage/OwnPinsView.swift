import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

/// What the author has in their head about somebody, and what else they gave them: the note the book keeps with a person or a
/// place, then the notes from the pinboard, then pictures, clippings and links. The notes are the same ones as on the board,
/// and are written here just as well, in the place where they stand.
///
/// On a card there is always one more line, to write another one. Elsewhere this is only there if there is something.
///
/// Nothing here moves while the author writes on the page. It comes up to date when they turn to the app.
public final class OwnPinsView: NSView {
    enum Entry: Hashable {
        /// What the file has about a person or a place.
        case own(ItemID, String)
        case note(PinID, String)
        case other(PinID, Pin.Content)

        /// What it is, whatever it says at the moment.
        var id: UUID { switch self { case .own(let id, _): id.uuid; case .note(let id, _), .other(let id, _): id.uuid } }
        var isNote: Bool { if case .other = self { false } else { true } }
    }

    /// The one that is being written, in the place where it stands or will stand.
    private struct Writer {
        let view: NSView, paper: NotePaper
        /// It began as a new one.
        let isNew: Bool
        /// Which one it is, once there are words.
        let id: () -> UUID?
        let end: () -> Void
    }

    /// Shows a pin on the board.
    public var onReveal: (PinID) -> Void = { _ in }
    /// Something can't be done, in words for the author.
    public var onProblem: (String) -> Void = { _ in }
    /// The author is done with a note and went nowhere else, so somebody else here takes the keyboard.
    public var onDone: () -> Void = {}
    /// Files and pictures dropped on a note are for whoever it stands on.
    public weak var taker: TakingView?
    private let desk: PinboardDesk
    private var session: ProjectSession { desk.session }
    private var subjects: [Subject] = []
    /// What they are called, where another note can be written.
    private var name: String?
    private(set) var entries: [Entry] = []
    private(set) var rows: [PinRow] = []
    let line = WriteLine()
    private let heading: NSTextField?, scroll = RestingScroll(), stack = Stack()
    private var high: NSLayoutConstraint?
    private var writer: Writer?
    private var clicks: Any?
    /// More than this is scrolled by itself.
    public var most: CGFloat = 220 { didSet { needsLayout = true } }
    /// A longer note is cut, and ends with "…".
    public var lines = 4 { didSet { needsLayout = true } }
    private let margin: CGFloat

    /// - Parameter heading: nil where it stands below one that already says what this is.
    public init(_ desk: PinboardDesk, heading words: String?, margin: CGFloat) {
        self.desk = desk
        self.margin = margin
        heading = words.map { NSTextField(labelWithString: $0) }
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        heading?.font = .systemFont(ofSize: NSFont.preferredFont(forTextStyle: .subheadline).pointSize, weight: .semibold)
        heading?.textColor = RowLook.quiet
        heading?.setAccessibilitySubrole(.init(rawValue: "AXHeading"))
        scroll.documentView = stack
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        line.target = self
        line.action = #selector(writeNew)
        for part in [heading, scroll].compactMap(\.self) as [NSView] { addSubview(part) }
        high = heightAnchor.constraint(equalToConstant: 0)
        high?.priority = .init(999)
        high?.isActive = true
        isHidden = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("In your head")
        setAccessibilityIdentifier("InYourHead")
        session.observe(self) { [weak self] _ in self?.refresh() }
        session.attention.observe(self) { [weak self] in if $0 == .turned { self?.refresh() } }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    isolated deinit { listen(false) }

    public override var isFlipped: Bool { true }

    /// - Parameters:
    ///   - others: what belongs to these is here as well, below, such as what belongs to the chapter a scene is in.
    ///   - name: what the subject is called, if another note can be written here.
    public func show(_ subject: Subject?, with others: [Subject] = [], named name: String? = nil) {
        let all = subject.map { [$0] + others.filter { $0 != subject } } ?? [], isAnother = all != subjects
        if isAnother { finish(givesBack: false) }
        (subjects, self.name) = (all, subject == nil ? nil : name)
        if let name { line.words = Self.invitation(name) }
        refresh(isAtOnce: isAnother)
    }

    private static func invitation(_ name: String) -> String { "Write what you know about \(name)…" }

    public var textSize: CGFloat = PageLook.usualSize { didSet { if textSize != oldValue { fill() } } }

    /// - Parameter writing: a note that is here also while it has no words, because the author is still in it.
    static func entries(of subject: Subject, in project: Project, writing: UUID? = nil) -> [Entry] {
        var notes: [Entry] = [], others: [Entry] = []
        if subject.form == .item, let item = project.item(ItemID(subject.uuid)), !item.note.isEmpty || writing == item.id.uuid { notes.append(.own(item.id, item.note.string)) }
        for pin in project.belongings.pins(of: subject) {
            if case .note(let words) = pin.shows { notes.append(.note(pin.id, words.string)) } else { others.append(.other(pin.id, pin.shows)) }
        }
        return notes + others
    }

    /// - Parameter isAtOnce: for somebody else, as they are shown.
    public func refresh(isAtOnce: Bool = false) {
        guard isAtOnce || session.attention.allows(.onApp) else { return }
        // One note can belong to several of them.
        var seen: Set<UUID> = []
        let new = subjects.flatMap { Self.entries(of: $0, in: session.project, writing: writer?.id()) }.filter { seen.insert($0.id).inserted }
        guard new != entries || views != stack.subviews else { return }
        entries = new
        fill()
    }

    /// Everything in its order. The line stands where the next note will be, so a new one stays where it was written.
    private var views: [NSView] {
        let notes = rows.filter(\.isNote), others = rows.filter { !$0.isNote }
        var views: [NSView] = notes, next: NSView? = name != nil && session.isEditable ? line : nil
        if let writer {
            if writer.isNew { next = nil }
            views.insert(writer.view, at: entries.filter(\.isNote).firstIndex { $0.id == writer.id() } ?? notes.count)
        }
        return views + [next].compactMap(\.self) + others
    }

    /// A row stays the same one when its words change.
    private func fill() {
        let old = Dictionary(rows.map { ($0.entry.id, $0) }) { first, _ in first }, scale = textSize / PageLook.usualSize
        rows = entries.filter { $0.id != writer?.id() }.map { entry in
            let row = old[entry.id] ?? PinRow(entry)
            row.entry = entry
            row.scale = scale
            row.target = self
            row.action = #selector(open(_:))
            return row
        }
        line.scale = scale
        writer?.paper.editor.ink = (PinRow.font(scale), PinColor.noteInk)
        let views = self.views
        if stack.subviews != views { stack.subviews = views }
        isHidden = views.isEmpty
        needsLayout = true
    }

    public override func layout() {
        super.layout()
        let top: CGFloat = heading == nil ? 8 : 32, width = max(bounds.width - margin * 2, 40)
        heading?.frame = NSRect(x: margin - 2, y: 12, width: width + 4, height: 16)
        var y: CGFloat = 0
        for view in stack.subviews {
            let height = switch view {
            case let row as PinRow: row.height(for: width, lines: lines)
            case line: line.height(for: width)
            default: writer.map { height(of: $0, for: width) } ?? 0
            }
            view.frame = NSRect(x: margin, y: y, width: width, height: height)
            y += height + 6
        }
        let all = max(y - 6, 0), shown = stack.subviews.isEmpty ? 0 : min(all, most) + top + 8
        stack.frame = NSRect(x: 0, y: 0, width: bounds.width, height: all)
        scroll.frame = NSRect(x: 0, y: top, width: bounds.width, height: max(min(all, bounds.height - top - 8), 0))
        if high?.constant != shown { high?.constant = shown }
    }

    public override func draw(_ dirty: NSRect) {
        // A heading separates it as well.
        guard heading == nil else { return }
        NSColor.separatorColor.setFill()
        NSRect(x: margin, y: 0, width: bounds.width - margin * 2, height: 1).fill()
    }

    // MARK: Writing

    @objc private func open(_ row: PinRow) {
        switch row.entry {
        case .own(let id, _): write(.item(id))
        case .note(let id, _):
            if session.isEditable { write(.pin(id)) } else { onReveal(id) }
        case .other(let id, _): onReveal(id)
        }
    }

    /// Another note, with its first letter. Without one there never was any.
    @objc public func writeNew() { write(nil) }

    /// The words of the note that is being written, for whoever puts words there that the author typed.
    var page: NSTextView? { writer.flatMap { ($0.paper.editor.view as? NSScrollView)?.documentView as? NSTextView } }

    private func write(_ jotting: Jotting?) {
        finish(givesBack: false)
        guard session.isEditable, let subject = subjects.first else { return }
        session.endRun()
        let paper = NotePaper(session, desk.clipboard, margin: PinRow.margin, corner: PinRow.corner), editor = paper.editor, spoken = "In your head"
        if case .item(let id)? = jotting {
            editor.onLeave = { [weak self] in self?.finish(givesBack: true) }
            editor.onLeftBehind = { [weak self] in self?.onProblem($0) }
            editor.show(jotting, spoken: spoken)
            writer = Writer(view: paper, paper: paper, isNew: false, id: { id.uuid }) { [session] in
                editor.show(nil, spoken: "")
                session.endRun()
            }
        } else {
            let note = NewNoteView(desk, on: paper, isOnCard: true, hint: line.words)
            note.onLeave = { [weak self] in self?.finish(givesBack: true) }
            note.onProblem = { [weak self] in self?.onProblem($0) }
            var pin: PinID?
            if case .pin(let id)? = jotting { pin = id }
            note.begin(for: subject, spoken: spoken, goingOnIn: pin)
            writer = Writer(view: note, paper: paper, isNew: pin == nil, id: { [weak note] in note?.pin?.uuid }) { note.end() }
        }
        if let taker { editor.pass(taker.types) { [weak taker] drag in taker.flatMap { $0.bringsFile(drag) ? $0 : nil } } }
        editor.onGrow = { [weak self, weak paper] in if paper != nil, self?.writer?.paper === paper { self?.grow() } }
        editor.onCaret = { [weak self] in self?.showCaret() }
        editor.onKeyboardGone = { [weak self, weak paper] in
            // Once it is where it goes. It can be on its way back.
            DispatchQueue.main.async { if let self, let writer = self.writer, writer.paper === paper, !self.hasKeyboard(writer) { self.finish(givesBack: false) } }
        }
        listen(true)
        fill()
        grow()
        editor.focus()
        showCaret()
    }

    /// A new one is never lower than the line it began on, or its first letter would pull up what is below.
    private func height(of writer: Writer, for width: CGFloat) -> CGFloat {
        max(writer.paper.editor.height(for: width), writer.isNew ? line.height(for: width) : PinRow.least)
    }

    private func hasKeyboard(_ writer: Writer) -> Bool { (window?.firstResponder as? NSView)?.isDescendant(of: writer.view) == true }

    /// As on the board, a note without words goes away.
    /// - Parameter givesBack: the author went nowhere else, so the keyboard needs somebody.
    private func finish(givesBack: Bool) {
        guard let old = writer else { return }
        let hadKeyboard = hasKeyboard(old)
        writer = nil
        listen(false)
        if hadKeyboard, givesBack { onDone() }
        old.end()
        session.attention.turned()
        refresh(isAtOnce: true)
    }

    /// A click on empty ground takes the keyboard from nobody, and still says that the author is done.
    private func listen(_ isListening: Bool) {
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = isListening ? NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, let writer = self.writer, event.window === self.window,
                      !writer.view.visibleRect.contains(writer.view.convert(event.locationInWindow, from: nil)) else { return }
                // After whatever the click is for.
                DispatchQueue.main.async { if self.writer?.view === writer.view { self.finish(givesBack: true) } }
            }
            return event
        } : nil
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { finish(givesBack: false) }
    }

    /// The note has as many lines as its words need, at once, and what is below makes room.
    private func grow() {
        guard let writer, height(of: writer, for: max(bounds.width - margin * 2, 40)) != writer.view.frame.height else { return }
        needsLayout = true
        layoutSubtreeIfNeeded()
        enclosingScrollView?.layoutSubtreeIfNeeded()
        // The text scrolled up by a line before there was room for it.
        page?.scroll(.zero)
        showCaret()
    }

    private func showCaret() {
        guard window != nil, let writer else { return }
        let caret = convert(writer.paper.editor.caret, from: writer.paper.editor.view).insetBy(dx: 0, dy: -PinRow.margin.height - 2)
        stack.scrollToVisible(stack.convert(caret, from: self))
        scrollToVisible(caret)
    }

    private final class Stack: NSView { override var isFlipped: Bool { true } }
}

/// A piece of paper in a card, to press.
class PaperRow: NSButton {
    var scale: CGFloat = 1 { didSet { if scale != oldValue { needsDisplay = true } } }
    fileprivate(set) var isPointedAt = false { didSet { if isPointedAt != oldValue { needsDisplay = true } } }
    /// Around the words, the same as in the note that is being written, so that nothing moves when that begins.
    static let margin = NSSize(width: 10, height: 7), corner: CGFloat = 8, least: CGFloat = 32

    init() {
        super.init(frame: .zero)
        isBordered = false
        title = ""
        focusRingType = .default
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override func mouseEntered(with event: NSEvent) { isPointedAt = true }
    override func mouseExited(with event: NSEvent) { isPointedAt = false }
    override func drawFocusRingMask() { shape.fill() }
    override var focusRingMaskBounds: NSRect { bounds }

    fileprivate var shape: NSBezierPath { NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: Self.corner, yRadius: Self.corner) }

    static func font(_ scale: CGFloat) -> NSFont { .systemFont(ofSize: (13 * scale).rounded()) }

    static func set(_ words: String, _ scale: CGFloat, _ color: NSColor) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 3
        return NSAttributedString(string: words, attributes: [.font: font(scale), .foregroundColor: color, .paragraphStyle: style])
    }

    /// How high these words are, and how many characters are in the lines there is room for.
    static func measure(_ text: NSAttributedString, width: CGFloat, lines: Int = .max) -> (height: CGFloat, end: Int) {
        let storage = NSTextStorage(attributedString: text), layout = NSLayoutManager(), container = NSTextContainer(size: NSSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        var count = 0, end = 0
        layout.enumerateLineFragments(forGlyphRange: layout.glyphRange(for: container)) { _, _, _, glyphs, stop in
            if count == lines { return stop.pointee = true }
            count += 1
            end = NSMaxRange(layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil))
        }
        return (layout.usedRect(for: container).height.rounded(.up), end)
    }
}

/// One line that says what can be written here. A click, and the note is in its place.
final class WriteLine: PaperRow {
    var words = "" {
        didSet {
            guard words != oldValue else { return }
            setAccessibilityLabel(words)
            needsDisplay = true
        }
    }

    override init() {
        super.init()
        setAccessibilityIdentifier("WriteNote")
        setAccessibilityHelp("Begins a note. It stays out of the book.")
        toolTip = "It stays out of the book"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private var text: NSAttributedString { Self.set(words, scale, isPointedAt || isHighlighted ? PinColor.noteInk.withAlphaComponent(0.7) : RowLook.quiet) }

    func height(for width: CGFloat) -> CGFloat { max(Self.measure(text, width: width - Self.margin.width * 2).height + Self.margin.height * 2, Self.least) }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .iBeam) }

    override func draw(_ dirty: NSRect) {
        if isPointedAt || isHighlighted {
            PinColor.note.withAlphaComponent(isHighlighted ? 1 : 0.6).setFill()
            shape.fill()
        }
        PinColor.edge.setStroke()
        shape.stroke()
        text.draw(with: bounds.insetBy(dx: Self.margin.width, dy: Self.margin.height), options: [.usesLineFragmentOrigin])
    }
}

/// One of them, as a small piece of paper to press.
final class PinRow: PaperRow {
    var entry: OwnPinsView.Entry { didSet { if entry != oldValue { describe() } } }

    init(_ entry: OwnPinsView.Entry) {
        self.entry = entry
        super.init()
        describe()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private func describe() {
        setAccessibilityLabel(words)
        toolTip = isNote ? nil : "Show on the pinboard"
        setAccessibilityHelp(isNote ? "Opens the note" : "Shows it on the pinboard")
        needsDisplay = true
    }

    var isNote: Bool { entry.isNote }
    var words: String {
        switch entry {
        case .own(_, let words), .note(_, let words): words
        case .other(_, let content): PinFace.name(content)
        }
    }

    private var indent: CGFloat { isNote ? Self.margin.width : 32 }
    /// What fits into the lines there are, and for which words and width that was found out.
    private var fitted: (words: String, width: CGFloat, lines: Int, scale: CGFloat, text: NSAttributedString, height: CGFloat)?

    /// The words as they are seen in so many lines. Lines without words would only take the room of others, and whoever looks
    /// at the first word would never know that there is more. So they are left out here, and what is cut ends with "…".
    private func fit(_ width: CGFloat, _ lines: Int) -> (text: NSAttributedString, height: CGFloat) {
        if let fitted, fitted.words == words, fitted.width == width, fitted.lines == lines, fitted.scale == scale { return (fitted.text, fitted.height) }
        func set(_ words: String) -> NSAttributedString { Self.set(words, scale, isNote ? PinColor.noteInk : PinColor.ink) }
        let whole = words.split(whereSeparator: \.isNewline).filter { !$0.allSatisfy(\.isWhitespace) }.joined(separator: "\n")
        let room = max(width - indent - Self.margin.width, 20)
        var text = set(whole), end = Self.measure(text, width: room, lines: lines).end
        if end < text.length {
            var shown = Substring((whole as NSString).substring(to: end))
            repeat {
                while shown.last?.isWhitespace == true { shown.removeLast() }
                text = set(shown + "…")
                end = Self.measure(text, width: room, lines: lines).end
                if end < text.length { shown = shown.dropLast() }
            } while end < text.length && !shown.isEmpty
        }
        let height = Self.measure(text, width: room).height
        fitted = (words, width, lines, scale, text, height)
        return (text, height)
    }

    /// What can be read in the row.
    var seen: String { fitted?.text.string ?? "" }

    func height(for width: CGFloat, lines: Int) -> CGFloat { max(fit(width, isNote ? lines : min(lines, 2)).height + Self.margin.height * 2, Self.least) }

    override func draw(_ dirty: NSRect) {
        (isNote ? PinColor.note : PinColor.paper).setFill()
        shape.fill()
        if isHighlighted || isPointedAt {
            (isHighlighted ? NSColor.tertiarySystemFill : .quaternarySystemFill).setFill()
            shape.fill()
        }
        PinColor.edge.setStroke()
        shape.stroke()
        if case .other(_, let content) = entry { PinFace.symbol(PinFace.icon(content), CGRect(x: 10, y: bounds.midY - 8, width: 16, height: 16), PinColor.quiet) }
        let text = fitted?.text ?? fit(bounds.width, 4).text
        text.draw(with: CGRect(x: indent, y: Self.margin.height, width: bounds.width - indent - Self.margin.width, height: bounds.height), options: [.usesLineFragmentOrigin])
    }
}
