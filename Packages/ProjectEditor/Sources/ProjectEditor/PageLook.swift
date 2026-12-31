import AppKit
import ProjectModel
import ProjectSession

/// The app's own colours, from docs/DESIGN.md.
public enum PageColor {
    /// The accent as a line or caret on the page. Lavender itself is too pale to be seen there.
    /// Someone who chose another accent colour in System Settings gets theirs.
    public static let line = NSColor(name: "PageLine") { appearance in
        if let chosen = chosenAccent(in: appearance) { return chosen }
        return appearance.isDark
            ? NSColor(srgbRed: 0xCD / 255, green: 0xC2 / 255, blue: 0xF2 / 255, alpha: 1)
            : appearance.isHighContrast
                ? NSColor(srgbRed: 0x4F / 255, green: 0x3D / 255, blue: 0x9C / 255, alpha: 1)
                : NSColor(srgbRed: 0x7A / 255, green: 0x68 / 255, blue: 0xC4 / 255, alpha: 1)
    }

    /// The words on the page. White on a dark page glows, and makes the letters look bolder than they are.
    public static let text = NSColor(name: "PageText") { wordColor(isDark: $0.isDark, isHighContrast: $0.isHighContrast) }

    static func wordColor(isDark: Bool, isHighContrast: Bool) -> NSColor {
        isDark && !isHighContrast ? NSColor(srgbRed: 0xDC / 255, green: 0xDA / 255, blue: 0xE1 / 255, alpha: 1) : .textColor
    }

    /// The dots under words marked as another language.
    static let foreign = NSColor(name: "PageForeign") { $0.isHighContrast ? .labelColor : .tertiaryLabelColor }

    /// The accent the person picked for the whole Mac, or nil when each app shows its own.
    public static func chosenAccent(in appearance: NSAppearance) -> NSColor? {
        // Absent means every app uses its own accent.
        guard UserDefaults.standard.object(forKey: "AppleAccentColor") != nil else { return nil }
        var color: NSColor?
        appearance.performAsCurrentDrawingAppearance { color = NSColor.controlAccentColor.usingColorSpace(.sRGB) }
        return color
    }
}

extension NSAppearance {
    public var isDark: Bool {
        let names: [NSAppearance.Name] = [
            .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
        ]
        let match = bestMatch(from: names)
        return match == .darkAqua || match == .accessibilityHighContrastDarkAqua
    }

    public var isHighContrast: Bool {
        let match = bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
        return match == .accessibilityHighContrastAqua || match == .accessibilityHighContrastDarkAqua
    }
}

/// How text looks on the page at one text size. Everything here is for show and is never saved.
@MainActor
public final class PageLook {
    public static let sizes: [CGFloat] = [13, 15, 17, 19, 22, 26, 31, 37]
    public static let usualSize: CGFloat = 17

    public let size: CGFloat
    /// What the project is. In a script names stand in capitals and asides in brackets.
    public let form: ProjectForm
    /// About seventy letters, the width of a line in a well set book.
    public var columnWidth: CGFloat { (size * 36).rounded() }
    /// The least width in which writing is still comfortable: lines of about forty-five letters, and the margins.
    public var comfortableWidth: CGFloat {
        let column = size * 24
        // The margins are a share of the width that is being looked for.
        let width = column / (1 - 2 * Self.marginShare)
        return (column + Self.margin(for: width) * 2).rounded(.up)
    }

    private static let marginShare: CGFloat = 0.06
    static func margin(for width: CGFloat) -> CGFloat { min(max(24, width * marginShare), 64) }

    /// The space around a scene break. The mark is drawn in the middle of it.
    public var sceneGap: CGFloat { (size * 3.6).rounded() }

    /// How far text such as a quote is set in.
    var indent: CGFloat { (size * 1.6).rounded() }
    private var quoteSize: CGFloat { (size * 0.94).rounded() }

    /// How far an aside is set in, from both sides.
    private var asideIndent: CGFloat { indent * 3 }
    /// The edges between which a mark stands that the page puts around words.
    func inset(ofMarkAround kind: BlockKind) -> CGFloat { kind == .parenthetical ? asideIndent : indent }

    /// The marks of a quote, or the brackets of an aside, in the letters of its words.
    func quoteMark(_ words: String, around kind: BlockKind = .quote, isRightToLeft: Bool) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        // Pointed marks turn around with the direction of the text.
        style.baseWritingDirection = isRightToLeft ? .rightToLeft : .leftToRight
        return NSAttributedString(string: words, attributes: [
            .font: kind == .parenthetical ? Self.font(size, italic: true) : Self.font(quoteSize),
            .foregroundColor: PageColor.text, .paragraphStyle: style.copy(),
        ])
    }

    /// The name of an element, looking the way the element does on the page.
    public struct Sample {
        public let text: NSAttributedString
        /// Set in from the edge, as on the page but never by more than fits in a list.
        public let indent: CGFloat
        /// A letter has a line down its side.
        public let hasEdge: Bool
    }

    public func sample(of element: ProjectForm.TextElement, in language: LanguageTag) -> Sample {
        let block = TextBlock(header: BlockHeader(id: BlockID(UUID()), kind: element.kind, level: element.level), inlines: [
            .text(ExactString(element.title), .none),
        ])
        let looks = attributes(block.header, .none, startsScene: false)
        let marks = QuotationMarks.around([block], in: language).first ?? nil
        let title = form.shown(block, language: language).plainWords
        return Sample(
            text: NSAttributedString(string: (marks?.before ?? "") + title + (marks?.after ?? ""), attributes: [
                .font: looks[.font] ?? Self.font(size),
            ]),
            indent: min((looks[.paragraphStyle] as? NSParagraphStyle)?.firstLineHeadIndent ?? 0, size),
            hasEdge: element.kind == .letter
        )
    }

    /// Something on the page that is not a letter, with everything it needs to be drawn and spoken.
    func element(_ inline: Inline, number: Int, mark: MarkedSection.Mark? = nil, in header: BlockHeader) -> [NSAttributedString.Key: Any] {
        let style = attributes(header, .none, startsScene: false)[.paragraphStyle] as? NSParagraphStyle
        let inset = max(style?.headIndent ?? 0, style?.firstLineHeadIndent ?? 0) + abs(min(style?.tailIndent ?? 0, 0))
        let looks = PageElement.Looks(size: size, inset: inset, mark: mark)
        switch inline {
        case .text: return [:]
        case .footnote(let note):
            let words = note.content.words
            return [
                .attachment: PageElement(.note(id: note.id, number: number, words: words), looks),
                .cursor: NSCursor.pointingHand, .toolTip: words.isEmpty ? "Footnote \(number)" : words,
            ]
        case .picture(let picture): return [.attachment: PageElement(.picture(picture), looks)]
        case .unknown: return [.attachment: PageElement(.unknown, looks)]
        }
    }

    private struct MarkKey: Hashable { var words: String, kind: BlockKind }
    private var markWidths: [MarkKey: CGFloat] = [:]

    func width(ofQuoteMark words: String, around kind: BlockKind = .quote) -> CGFloat {
        let key = MarkKey(words: words, kind: kind)
        if let known = markWidths[key] { return known }
        let line = CTLineCreateWithAttributedString(quoteMark(words, around: kind, isRightToLeft: false))
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        markWidths[key] = width
        return width
    }

    private struct Key: Hashable {
        var kind: BlockKind
        var level: Int?
        var styles: Set<InlineStyle>
        var startsScene: Bool
        var endsVerse: Bool
        var isRightToLeft: Bool
        /// Set only for words in another language than the text around them.
        var language: LanguageTag?
    }

    private var known: [Key: [NSAttributedString.Key: Any]] = [:]

    public init(size: CGFloat = PageLook.usualSize, form: FormID = .novel) {
        self.size = size
        self.form = ProjectForm.named(form)
    }

    /// A serif in the system's own family, which reads like a book and not like a form.
    public static func font(_ size: CGFloat, weight: NSFont.Weight = .regular, italic: Bool = false) -> NSFont {
        let system = NSFont.systemFont(ofSize: size, weight: weight)
        var descriptor = system.fontDescriptor.withDesign(.serif) ?? system.fontDescriptor
        if italic { descriptor = descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.italic)) }
        return NSFont(descriptor: descriptor, size: size) ?? system
    }

    func attributes(
        _ header: BlockHeader, _ marks: Marks, startsScene: Bool, endsVerse: Bool = false, isRightToLeft: Bool = false
    ) -> [NSAttributedString.Key: Any] {
        let key = Key(
            kind: header.kind, level: header.level, styles: marks.styles.filter(\.isLook), startsScene: startsScene,
            endsVerse: endsVerse, isRightToLeft: isRightToLeft, language: marks.language ?? header.language
        )
        if let known = known[key] { return known }
        let made = make(key)
        known[key] = made
        return made
    }

    private func make(_ key: Key) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = (size * 0.44).rounded()
        style.paragraphSpacing = (size * 0.62).rounded()
        style.lineBreakStrategy = .pushOut
        // Said outright, because AppKit alone would order the letters rightly and still set them from the left edge.
        if key.isRightToLeft { style.baseWritingDirection = .rightToLeft }
        var fontSize = size
        var weight = NSFont.Weight.regular
        var isItalic = false

        switch key.kind {
        case .heading:
            fontSize = (size * (key.level ?? 1 == 1 ? 1.4 : 1.18)).rounded()
            weight = .semibold
            style.paragraphSpacingBefore = size
        case .quote:
            // A little smaller and set in from both sides, as in print. The opening mark hangs in the space.
            fontSize = quoteSize
            style.headIndent = indent
            style.firstLineHeadIndent = indent
            style.tailIndent = -indent
        case .letter:
            // At full size, because a letter is often long. A line down its side tells it from a quote.
            style.headIndent = indent
            style.firstLineHeadIndent = indent
        case .epigraph:
            isItalic = true
            style.headIndent = indent
            style.firstLineHeadIndent = indent
        case .verse:
            if !key.endsVerse { style.paragraphSpacing = 0 }
            style.firstLineHeadIndent = indent
            style.headIndent = indent * 2
        case .sceneHeading:
            weight = .semibold
            style.paragraphSpacingBefore = (size * 0.6).rounded()
        case .cue:
            weight = .medium
            style.paragraphSpacing = 0
            style.firstLineHeadIndent = indent * 5
            style.headIndent = indent * 5
        case .dialogue:
            style.firstLineHeadIndent = indent * 2
            style.headIndent = indent * 2
            style.tailIndent = -indent * 2
        case .parenthetical:
            isItalic = true
            style.paragraphSpacing = 0
            style.firstLineHeadIndent = asideIndent
            style.headIndent = asideIndent
            style.tailIndent = -asideIndent
        case .transition: style.alignment = .right
        case .stageDirection: isItalic = true
        default: break
        }
        if key.startsScene { style.paragraphSpacingBefore = sceneGap }

        // Emphasis inside text that is already italic stands upright, as in print.
        if key.styles.contains(.emphasis) { isItalic.toggle() }
        if key.styles.contains(.strong) { weight = .bold }
        var attributes: [NSAttributedString.Key: Any] = [
            .font: Self.font(fontSize, weight: weight, italic: isItalic),
            .foregroundColor: PageColor.text,
            .paragraphStyle: style.copy(),
        ]
        if let language = key.language {
            // For the Mac's own use: letters that differ between languages, and reading aloud.
            attributes[.languageIdentifier] = language.name.string
            attributes[.underlineStyle] = NSUnderlineStyle([.single, .patternDot]).rawValue
            attributes[.underlineColor] = PageColor.foreign
        }
        if key.styles.contains(.underline) { 
            attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
            attributes[.underlineColor] = nil
        }
        if key.styles.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        return attributes
    }
}
