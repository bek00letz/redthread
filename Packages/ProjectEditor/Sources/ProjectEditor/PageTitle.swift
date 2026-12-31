import AppKit

/// The title above the text. It is an ordinary text field that looks like part of the page.
final class PageTitle: NSTextField {
    /// The author is in the title now.
    var onKeyboard: () -> Void = {}

    init() {
        super.init(frame: .zero)
        isBordered = false
        drawsBackground = false
        focusRingType = .none
        usesSingleLineMode = false
        maximumNumberOfLines = 0
        lineBreakMode = .byWordWrapping
        cell?.wraps = true
        cell?.isScrollable = false
        // Every letter goes into the project at once, so its undo is the only one.
        cell?.allowsUndo = false
        textColor = PageColor.text
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override class var cellClass: AnyClass? {
        get { TitleCell.self }
        set {}
    }

    /// Decides how the words are hyphenated, if they have to be.
    var language = "" { didSet { if language != oldValue { widest = nil } } }
    private var full: CGFloat = 0, least: CGFloat = 0
    private var name = ""
    /// Even at the smallest size a word is wider than the page.
    private(set) var breaksWords = false
    /// The width of the longest word at the full size. Measured once for as long as the words stay the same.
    private var widest: (words: String, width: CGFloat)?
    /// The space a field leaves at each side of its text.
    static let padding: CGFloat = 2

    /// - Parameters:
    ///   - size: how large the title is wherever its words fit.
    ///   - least: how small it may get so that they do.
    func dress(_ size: CGFloat, least: CGFloat) {
        full = size
        self.least = min(least, size)
        widest = nil
        font = PageLook.font(size, weight: .bold)
    }

    /// What the chapter is called while it has no title of its own. It has to be as easy to read as a title.
    func setName(_ name: String) {
        self.name = name
        dressName()
    }

    private func dressName() {
        placeholderAttributedString = NSAttributedString(string: name, attributes: [
            .font: font ?? .systemFont(ofSize: 0), .foregroundColor: NSColor.secondaryLabelColor,
        ])
    }

    // MARK: Long words

    /// Takes the largest size at which the longest word fits on a line. Titles of ordinary words always have the full
    /// size, so nothing changes while they are typed or the window gets narrower. Only a word that is too long even at
    /// the smallest size is broken, with a hyphen where its language has one.
    func fit(_ width: CGFloat) {
        let words = stringValue.isEmpty ? name : stringValue, room = width - Self.padding * 2 - 1
        if widest?.words != words { widest = (words, longestWord(in: words, full)) }
        var size = full, now = widest?.width ?? 0
        // Letters are drawn a little wider at small sizes, so the first guess may be slightly too large.
        while now > room, size > least {
            size = max(least, min(size - 0.1, size * room / now))
            now = longestWord(in: words, size)
        }
        let breaks = now > room
        if font?.pointSize != size {
            font = PageLook.font(size, weight: .bold)
            dressName()
        }
        if breaks || breaksWords {
            breaksWords = breaks
            hyphenate()
        }
    }

    private func longestWord(in words: String, _ size: CGFloat) -> CGFloat {
        let font = PageLook.font(size, weight: .bold), text = words as NSString
        // What can stand on a line of its own is no matter of spaces: some languages have none, and a word can have a
        // hyphen already.
        let all = CFRange(location: 0, length: text.length)
        let units = CFStringTokenizerCreate(nil, text, all, kCFStringTokenizerUnitLineBreak, Locale(identifier: language) as CFLocale)
        var widest: CGFloat = 0
        while !CFStringTokenizerAdvanceToNextToken(units).isEmpty {
            let unit = CFStringTokenizerGetCurrentTokenRange(units)
            let word = text.substring(with: NSRange(location: unit.location, length: unit.length)).trimmingCharacters(in: .whitespacesAndNewlines)
            widest = max(widest, (word as NSString).size(withAttributes: [.font: font]).width)
        }
        return widest
    }

    private var style: NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        style.baseWritingDirection = baseWritingDirection
        // Only where not even one whole word fits on the line. Everywhere else words go to the next one in full.
        style.hyphenationFactor = breaksWords ? 0.01 : 0
        return style
    }

    private func hyphenate() {
        let more: [NSAttributedString.Key: Any] = [.paragraphStyle: style, .languageIdentifier: language]
        guard let editor = currentEditor() as? NSTextView, let storage = editor.textStorage else {
            guard !stringValue.isEmpty else { return }
            let look: [NSAttributedString.Key: Any] = [.font: font ?? .systemFont(ofSize: 0), .foregroundColor: textColor ?? .textColor]
            attributedStringValue = NSAttributedString(string: stringValue, attributes: look.merging(more) { $1 })
            return
        }
        // While it is typed in, the words belong to the field's editor.
        storage.addAttributes(more, range: NSRange(location: 0, length: storage.length))
        editor.typingAttributes.merge(more) { $1 }
    }

    override func becomeFirstResponder() -> Bool {
        let took = super.becomeFirstResponder()
        if took { onKeyboard() }
        if took, breaksWords { hyphenate() }
        return took
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        if breaksWords, currentEditor() == nil { hyphenate() }
    }

    // MARK: Where the words are

    /// The words laid out as they are in the field, which doesn't say where they are.
    func laidOut(in width: CGFloat) -> (text: NSTextStorage, layout: NSLayoutManager, container: NSTextContainer) {
        let text = NSTextStorage(string: stringValue, attributes: [
            .font: font ?? .systemFont(ofSize: 0), .paragraphStyle: style, .languageIdentifier: language,
        ])
        let layout = NSLayoutManager(), container = NSTextContainer(size: NSSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = Self.padding
        layout.addTextContainer(container)
        text.addLayoutManager(layout)
        // A hyphen is one more glyph, and only laying out puts it in. Whoever counts glyphs before that is off by one.
        layout.ensureLayout(for: container)
        return (text, layout, container)
    }

    func height(for width: CGFloat) -> CGFloat {
        guard let cell else { return 0 }
        let bounds = NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude)
        if breaksWords, !stringValue.isEmpty {
            let page = laidOut(in: cell.titleRect(forBounds: bounds).width)
            return page.layout.usedRect(for: page.container).height.rounded(.up)
        }
        // An empty field would measure its placeholder's font, but not its wrapping.
        let measured = stringValue.isEmpty
            ? placeholderAttributedString?.boundingRect(
                with: NSSize(width: width - Self.padding * 2, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin]
            ).height ?? 0
            : cell.cellSize(forBounds: bounds).height
        return max(measured, cell.cellSize(forBounds: bounds).height).rounded(.up)
    }
}

/// A field tells nobody about a character that is still being composed. This one does, so it is in the project at once like
/// every other letter, and can't be lost with whatever happens next.
private final class TitleCell: NSTextFieldCell {
    private final class Editor: NSTextView {
        override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
            super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
            didChangeText()
        }
    }

    private lazy var editor = {
        let editor = Editor()
        editor.isFieldEditor = true
        return editor
    }()

    override func fieldEditor(for view: NSView) -> NSTextView? { editor }
}
