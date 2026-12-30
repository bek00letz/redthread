import AppKit
import ProjectModel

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

    private struct Key: Hashable {
        var kind: BlockKind
        var level: Int?
        var styles: Set<InlineStyle>
        var startsScene: Bool
    }

    private var known: [Key: [NSAttributedString.Key: Any]] = [:]

    public init(size: CGFloat = PageLook.usualSize) { self.size = size }

    /// A serif in the system's own family, which reads like a book and not like a form.
    static func font(_ size: CGFloat, weight: NSFont.Weight = .regular, italic: Bool = false) -> NSFont {
        let system = NSFont.systemFont(ofSize: size, weight: weight)
        var descriptor = system.fontDescriptor.withDesign(.serif) ?? system.fontDescriptor
        if italic { descriptor = descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.italic)) }
        return NSFont(descriptor: descriptor, size: size) ?? system
    }

    func attributes(_ header: BlockHeader, _ marks: Marks, startsScene: Bool) -> [NSAttributedString.Key: Any] {
        let key = Key(kind: header.kind, level: header.level, styles: marks.styles, startsScene: startsScene)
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
        var fontSize = size
        var weight = NSFont.Weight.regular
        var isItalic = false
        let indent = (size * 1.6).rounded()

        switch key.kind {
        case .heading:
            fontSize = (size * (key.level ?? 1 == 1 ? 1.4 : 1.18)).rounded()
            weight = .semibold
            style.paragraphSpacingBefore = size
        case .quote, .letter:
            style.headIndent = indent
            style.firstLineHeadIndent = indent
            style.tailIndent = -indent
        case .epigraph:
            isItalic = true
            style.headIndent = indent
            style.firstLineHeadIndent = indent
        case .verse:
            style.paragraphSpacing = 0
            style.firstLineHeadIndent = indent
            style.headIndent = indent * 2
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
        if key.styles.contains(.underline) { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if key.styles.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        return attributes
    }
}
