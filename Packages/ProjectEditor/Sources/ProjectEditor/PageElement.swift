import AppKit
import ProjectModel
import ProjectSession

/// What stands on the page for something that is not a letter: a footnote, a picture, or an element from a newer
/// version. In the text each is one character, so it is selected, deleted, copied and undone like a letter.
///
/// AppKit compares the looks of the page with what they should be, so two of these are equal when they show the same.
final class PageElement: NSTextAttachment, @unchecked Sendable {
    enum Content: Hashable, Sendable {
        /// - Parameter words: what the note says, for VoiceOver and for pointing at it.
        case note(id: FootnoteID, number: Int, words: String)
        case picture(ProjectModel.Picture)
        /// Kept as it is, and written back untouched.
        case unknown
    }

    struct Looks: Hashable, Sendable {
        /// The size of the letters around it.
        var size: CGFloat
        /// How much narrower than the column its paragraph is.
        var inset: CGFloat = 0
        /// What happened to it since an older version.
        var mark: MarkedSection.Mark?
        /// Room behind it, where something else was cut or added.
        var gap: CGFloat = 0
    }

    let content: Content
    let looks: Looks

    @MainActor
    init(_ content: Content, _ looks: Looks) {
        self.content = content
        self.looks = looks
        super.init(data: nil, ofType: nil)
        attachmentCell = ElementCell(content, looks)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    @MainActor
    func with(gap: CGFloat) -> PageElement {
        var looks = looks
        looks.gap = gap
        return PageElement(content, looks)
    }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? PageElement else { return false }
        return other === self || (other.content == content && other.looks == looks)
    }

    override var hash: Int {
        var hasher = Hasher()
        hasher.combine(content)
        hasher.combine(looks)
        return hasher.finalize()
    }
}

extension PageElement {
    /// What VoiceOver says. A note that was changed is there twice, with one number.
    var label: String { Self.label(content, looks) }

    static func label(_ content: Content, _ looks: Looks) -> String {
        [looks.mark?.word.capitalized, content.label].compactMap { $0 }.joined(separator: ". ")
    }
}

extension PageElement.Content {
    /// What VoiceOver says.
    var label: String {
        switch self {
        case .note(_, let number, let words): words.isEmpty ? "Footnote \(number), empty" : "Footnote \(number), \(words)"
        case .picture(let picture):
            [picture.alternativeText.string.isEmpty ? "Picture without a description" : "Picture, \(picture.alternativeText)",
             picture.caption.words].filter { !$0.isEmpty }.joined(separator: ", ")
        case .unknown: "Made with a newer version. It is kept as it is."
        }
    }
}

extension [TextBlock] {
    /// The words alone, on one line.
    var words: String {
        map { $0.plainText.replacingOccurrences(of: "\u{FFFC}", with: "") }.joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Draws a page element and says how much room it takes.
final class ElementCell: NSTextAttachmentCell {
    private let content: PageElement.Content
    private let looks: PageElement.Looks

    init(_ content: PageElement.Content, _ looks: PageElement.Looks) {
        self.content = content
        self.looks = looks
        super.init(textCell: "")
        let role: NSAccessibility.Role = switch content {
        case .note: .button
        case .picture: .image
        case .unknown: .staticText
        }
        setAccessibilityRole(role)
        speak(as: PageElement.label(content, looks))
    }

    // MARK: Speaking

    /// AppKit hands this cell to VoiceOver, in the text where it stands and beside it. It stays the same one while the author types.
    private weak var page: WritingView?

    func speak(as label: String, on page: WritingView? = nil) {
        if let page { self.page = page }
        setAccessibilityLabel(label)
        if case .unknown = content { setAccessibilityValue(label) }
    }

    /// What a click does.
    override func accessibilityPerformPress() -> Bool {
        MainActor.assumeIsolated { page?.press(self) == true }
    }

    // AppKit copies a cell bit by bit, which Swift's own properties don't survive.
    override func copy(with zone: NSZone? = nil) -> Any { ElementCell(content, looks) }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    private static func shelf(_ container: NSTextContainer?) -> PictureShelf? {
        (container?.textView as? WritingView)?.owner?.pictures
    }

    // MARK: Room

    override func cellFrame(
        for container: NSTextContainer, proposedLineFragment line: NSRect, glyphPosition position: NSPoint,
        characterIndex index: Int
    ) -> NSRect {
        // AppKit lays the page out on the main thread, without saying so.
        nonisolated(unsafe) let container = container
        return MainActor.assumeIsolated { room(in: container) }
    }

    private func room(in container: NSTextContainer) -> NSRect {
        switch content {
        case .note(_, let number, _):
            let font = Self.numberFont(looks.size), text = Self.number(number, looks.size, .textColor)
            // Raised, and never making its line higher than the others.
            return NSRect(x: 0, y: (looks.size * 0.36).rounded(), width: text.size().width.rounded(.up) + 1 + looks.gap, height: font.capHeight.rounded(.up) + 1)
        case .unknown:
            let size = chip.size()
            return NSRect(x: 0, y: -(looks.size * 0.3).rounded(), width: min(size.width + looks.size * 1.6 + looks.gap, column(container)).rounded(.up), height: (looks.size * 1.35).rounded())
        case .picture(let picture):
            let width = column(container)
            let shelf = Self.shelf(container)
            // What only says that there is nothing to see needs no more than a strip.
            let size = shelf?.hasNothingToShow(picture.asset) == true
                ? NSSize(width: width, height: (looks.size * 3.4).rounded()) : Self.fit(shelf?.size(of: picture.asset), width)
            let caption = caption(picture)
            guard caption.length > 0 else { return NSRect(origin: .zero, size: size) }
            let height = caption.boundingRect(with: NSSize(width: width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin).height
            // As wide as the column, so that the caption has room under a small picture.
            return NSRect(x: 0, y: 0, width: width, height: size.height + captionGap + height.rounded(.up))
        }
    }

    private func column(_ container: NSTextContainer) -> CGFloat { max(40, container.size.width - looks.inset) }

    /// A picture is never made larger than it is, nor higher than about a page.
    static func fit(_ natural: NSSize?, _ width: CGFloat) -> NSSize {
        guard let natural, natural.width > 0, natural.height > 0 else {
            return NSSize(width: width, height: (min(width * 0.5, 240)).rounded())
        }
        let scale = min(1, width / natural.width, width * 1.3 / natural.height)
        return NSSize(width: max(1, (natural.width * scale).rounded()), height: max(1, (natural.height * scale).rounded()))
    }

    // MARK: Drawing

    override func draw(withFrame frame: NSRect, in view: NSView?) { draw(withFrame: frame, in: view, characterIndex: 0) }

    override func draw(withFrame frame: NSRect, in view: NSView?, characterIndex: Int, layoutManager: NSLayoutManager) {
        draw(withFrame: frame, in: view, characterIndex: characterIndex)
    }

    override func draw(withFrame frame: NSRect, in view: NSView?, characterIndex: Int) {
        var frame = frame
        frame.size.width -= looks.gap
        switch content {
        case .note(_, let number, _):
            let font = Self.numberFont(looks.size)
            // Its baseline is the lower edge of the frame.
            Self.number(number, looks.size, looks.mark == .cut ? ChangeLook.cut : PageColor.line)
                .draw(at: NSPoint(x: frame.minX, y: frame.maxY - font.ascender))
        case .unknown: drawChip(frame, "questionmark.square.dashed", chip)
        case .picture(let picture):
            draw(picture, frame, (view as? WritingView)?.owner?.pictures)
            // A picture hides the colour of the selection behind it.
            if let page = view as? WritingView, page.selectedRange().contains(characterIndex) {
                NSColor.selectedTextBackgroundColor.withAlphaComponent(0.4).setFill()
                frame.fill(using: .sourceOver)
            }
        }
        if let mark = looks.mark { ChangeLook.draw(mark, on: content, in: frame, looks.size) }
    }

    private static func numberFont(_ size: CGFloat) -> NSFont { PageLook.font((size * 0.68).rounded(), weight: .medium) }

    private static func number(_ number: Int, _ size: CGFloat, _ color: NSColor) -> NSAttributedString {
        NSAttributedString(string: "\(number)", attributes: [.font: numberFont(size), .foregroundColor: color])
    }

    private var captionGap: CGFloat { (looks.size * 0.5).rounded() }

    private func caption(_ picture: ProjectModel.Picture) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        return NSAttributedString(string: picture.caption.words, attributes: [
            .font: PageLook.font((looks.size * 0.82).rounded()), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: style,
        ])
    }

    private func draw(_ picture: ProjectModel.Picture, _ frame: NSRect, _ shelf: PictureShelf?) {
        let caption = caption(picture), state = shelf?.state(of: picture.asset) ?? .loading
        var area = frame
        if caption.length > 0 {
            let height = caption.boundingRect(with: NSSize(width: frame.width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin).height.rounded(.up)
            area.size.height = max(1, frame.height - height - captionGap)
            caption.draw(with: NSRect(x: frame.minX, y: area.maxY + captionGap, width: frame.width, height: height), options: .usesLineFragmentOrigin)
        }
        switch state {
        case .shown(let image, let natural):
            let size = Self.fit(natural, area.width)
            image.draw(
                in: NSRect(x: area.midX - size.width / 2, y: area.minY, width: size.width, height: min(size.height, area.height)),
                from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue]
            )
        // Only the place, without words that would flash by.
        case .loading: Self.sheet(area).fill()
        case .unreadable, .removed:
            let isRemoved = if case .removed = state { true } else { false }
            let words = NSAttributedString(string: isRemoved ? Self.removed : "This picture can’t be read", attributes: Self.quiet(looks.size))
            Self.sheet(area).fill()
            drawLine("photo", words, in: area)
        }
    }

    // MARK: Placeholders

    static let removed = "This picture was removed"

    private static func quiet(_ size: CGFloat) -> [NSAttributedString.Key: Any] {
        [.font: NSFont.systemFont(ofSize: (size * 0.76).rounded()), .foregroundColor: NSColor.secondaryLabelColor]
    }

    private var chip: NSAttributedString {
        NSAttributedString(string: "Made with a newer version", attributes: Self.quiet(looks.size))
    }

    private static func sheet(_ area: NSRect) -> NSBezierPath {
        NSColor.quaternarySystemFill.setFill()
        return NSBezierPath(roundedRect: area, xRadius: 6, yRadius: 6)
    }

    private func drawChip(_ frame: NSRect, _ symbol: String, _ words: NSAttributedString) {
        Self.sheet(frame).fill()
        drawLine(symbol, words, in: frame)
    }

    /// A symbol and words in the middle of an area. In a narrow one, only the symbol.
    private func drawLine(_ symbol: String, _ words: NSAttributedString, in area: NSRect) {
        let look = NSImage.SymbolConfiguration(pointSize: (looks.size * 0.76).rounded(), weight: .regular)
            .applying(.init(paletteColors: [.secondaryLabelColor]))
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(look)
        let icon = image?.size ?? .zero, gap = (looks.size * 0.35).rounded(), text = words.size()
        let hasWords = icon.width + gap + text.width <= area.width
        var x = area.midX - (hasWords ? icon.width + gap + text.width : icon.width) / 2
        image?.draw(
            in: NSRect(x: x, y: area.midY - icon.height / 2, width: icon.width, height: icon.height), from: .zero,
            operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil
        )
        x += icon.width + gap
        if hasWords { words.draw(at: NSPoint(x: x, y: area.midY - text.height / 2)) }
    }
}
