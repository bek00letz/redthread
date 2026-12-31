import AppKit
import ProjectEditor
import ProjectModel
import ProjectSession

/// What the author has in their head about somebody, and what else they gave them: the note the book keeps with a person or a
/// place, then the notes from the pinboard, then pictures, clippings and links. The notes are the same ones as on the board,
/// and are written here just as well. It is only there if there is something.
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
    }

    /// Shows a pin on the board.
    public var onReveal: (PinID) -> Void = { _ in }
    private let desk: PinboardDesk
    private var session: ProjectSession { desk.session }
    private var subjects: [Subject] = []
    private(set) var entries: [Entry] = []
    private(set) var rows: [PinRow] = []
    private let heading: NSTextField?, scroll = NSScrollView(), stack = Stack()
    private var high: NSLayoutConstraint?
    private let panel = SmallPanel()
    /// The note in the panel.
    private var writing: Jotting?
    /// More than this is scrolled.
    public var most: CGFloat = 220 { didSet { needsLayout = true } }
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
        for part in [heading, scroll].compactMap(\.self) as [NSView] { addSubview(part) }
        high = heightAnchor.constraint(equalToConstant: 0)
        high?.priority = .init(999)
        high?.isActive = true
        isHidden = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("In your head")
        setAccessibilityIdentifier("InYourHead")
        panel.onClose = { [weak self] in self?.closed() }
        session.observe(self) { [weak self] _ in self?.refresh() }
        session.attention.observe(self) { [weak self] in if $0 == .turned { self?.refresh() } }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    public override var isFlipped: Bool { true }

    /// - Parameter others: what belongs to these is here as well, below, such as what belongs to the chapter a scene is in.
    public func show(_ subject: Subject?, with others: [Subject] = []) {
        let all = subject.map { [$0] + others.filter { $0 != subject } } ?? [], isAnother = all != subjects
        subjects = all
        if isAnother { panel.close() }
        refresh(isAtOnce: isAnother)
    }

    public var textSize: CGFloat = PageLook.usualSize { didSet { if textSize != oldValue { fill() } } }

    /// - Parameter writing: a note that is here also while it has no words, because the author is still in it.
    static func entries(of subject: Subject, in project: Project, writing: Jotting? = nil) -> [Entry] {
        var notes: [Entry] = [], others: [Entry] = []
        if subject.form == .item, let item = project.item(ItemID(subject.uuid)), !item.note.isEmpty || writing == .item(item.id) { notes.append(.own(item.id, item.note.string)) }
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
        let new = subjects.flatMap { Self.entries(of: $0, in: session.project, writing: writing) }.filter { seen.insert($0.id).inserted }
        guard new != entries else { return }
        entries = new
        fill()
    }

    /// A row stays the same one when its words change. The panel hangs from it, and AppKit closes a panel whose view is gone.
    /// That happened on the way of an Escape, which then went on and closed the card as well.
    private func fill() {
        let old = Dictionary(rows.map { ($0.entry.id, $0) }) { first, _ in first }
        rows = entries.map { entry in
            let row = old[entry.id] ?? PinRow(entry)
            row.entry = entry
            row.scale = textSize / PageLook.usualSize
            row.target = self
            row.action = #selector(open(_:))
            return row
        }
        stack.subviews = rows
        isHidden = rows.isEmpty
        needsLayout = true
    }

    public override func layout() {
        super.layout()
        let top: CGFloat = heading == nil ? 8 : 28, width = max(bounds.width - margin * 2, 40)
        heading?.frame = NSRect(x: margin - 2, y: 8, width: width + 4, height: 16)
        var y: CGFloat = 0
        for row in rows {
            let height = row.height(for: width)
            row.frame = NSRect(x: margin, y: y, width: width, height: height)
            y += height + 6
        }
        let all = max(y - 6, 0), shown = rows.isEmpty ? 0 : min(all, most) + top + 8
        stack.frame = NSRect(x: 0, y: 0, width: bounds.width, height: all)
        scroll.frame = NSRect(x: 0, y: top, width: bounds.width, height: max(min(all, bounds.height - top - 8), 0))
        if high?.constant != shown { high?.constant = shown }
    }

    public override func draw(_ dirty: NSRect) {
        NSColor.separatorColor.setFill()
        NSRect(x: margin, y: 0, width: bounds.width - margin * 2, height: 1).fill()
    }

    // MARK: Opening

    @objc private func open(_ row: PinRow) {
        switch row.entry {
        case .own(let id, _): write(.item(id), from: row)
        case .note(let id, _):
            if session.isEditable { write(.pin(id), from: row) } else { onReveal(id) }
        case .other(let id, _): onReveal(id)
        }
    }

    private func write(_ jotting: Jotting, from row: NSView) {
        guard session.isEditable else { return }
        session.endRun()
        let page = NotePage(session, desk.clipboard, jotting) { [weak self] in self?.panel.close() }
        if panel.open(page, size: NSSize(width: 280, height: 180), .beside(row.bounds, of: row, .minX)) { writing = jotting }
    }

    private func closed() {
        session.endRun()
        // As on the board, a note without words goes away.
        if case .pin(let id) = writing { try? desk.takeOffIfEmpty(id) }
        writing = nil
        session.attention.turned()
        refresh()
    }

    private final class Stack: NSView { override var isFlipped: Bool { true } }
}

/// A note in a small panel, to write in.
private final class NotePage: NSViewController, KeyboardKeeper {
    private let paper: NotePaper

    init(_ session: ProjectSession, _ clipboard: Clipboard, _ jotting: Jotting, _ done: @escaping () -> Void) {
        paper = NotePaper(session, clipboard)
        paper.isFramed = false
        super.init(nibName: nil, bundle: nil)
        paper.editor.onLeave = done
        paper.editor.show(jotting, spoken: "In your head")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func loadView() { view = paper }
    func focus() { paper.editor.focus() }
}

/// One of them, as a small piece of paper to press.
final class PinRow: NSButton {
    var entry: OwnPinsView.Entry { didSet { if entry != oldValue { describe() } } }
    var scale: CGFloat = 1 { didSet { if scale != oldValue { needsDisplay = true } } }
    private var isPointedAt = false { didSet { if isPointedAt != oldValue { needsDisplay = true } } }
    private static let lines = 4

    init(_ entry: OwnPinsView.Entry) {
        self.entry = entry
        super.init(frame: .zero)
        isBordered = false
        title = ""
        focusRingType = .default
        describe()
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private func describe() {
        setAccessibilityLabel(words)
        toolTip = isNote ? nil : "Show on the pinboard"
        setAccessibilityHelp(isNote ? "Opens the note" : "Shows it on the pinboard")
        needsDisplay = true
    }

    override var isFlipped: Bool { true }
    override func mouseEntered(with event: NSEvent) { isPointedAt = true }
    override func mouseExited(with event: NSEvent) { isPointedAt = false }
    override func drawFocusRingMask() { shape.fill() }
    override var focusRingMaskBounds: NSRect { bounds }

    var isNote: Bool { if case .other = entry { false } else { true } }
    var words: String {
        switch entry {
        case .own(_, let words), .note(_, let words): words
        case .other(_, let content): PinFace.name(content)
        }
    }

    private var font13: NSFont { .systemFont(ofSize: (13 * scale).rounded()) }
    private var text: NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 2
        return NSAttributedString(string: words, attributes: [.font: font13, .foregroundColor: isNote ? PinColor.noteInk : PinColor.ink, .paragraphStyle: style])
    }

    private var indent: CGFloat { isNote ? 10 : 32 }

    func height(for width: CGFloat) -> CGFloat {
        let line = NSLayoutManager().defaultLineHeight(for: font13) + 2
        let needed = text.boundingRect(with: CGSize(width: width - indent - 10, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading]).height
        return max(min(needed, line * CGFloat(isNote ? Self.lines : 2)).rounded(.up) + 14, 32)
    }

    private var shape: NSBezierPath { NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8) }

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
        let room = CGRect(x: indent, y: 7, width: bounds.width - indent - 10, height: bounds.height - 13)
        text.draw(with: room, options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine])
    }
}
