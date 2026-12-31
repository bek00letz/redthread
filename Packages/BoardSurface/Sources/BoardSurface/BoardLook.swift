import AppKit

/// Every visible choice about a board, in one place.
public struct BoardLook {
    public enum Ground: Sendable { case plain, dots }
    /// What a card does on a dark board: a deep shade of its colour, or the pastel itself.
    public enum DarkCards: Sendable { case deep, pastel }

    public var ground = Ground.plain
    public var darkCards = DarkCards.deep
    /// The accent as a line: around what is picked, and where something lines up. The app gives its own.
    public var accent = NSColor.controlAccentColor

    public init() {}

    var groundColor = NSColor(name: "BoardGround") { $0.isDark ? NSColor(rgb: 0x201F26) : NSColor(rgb: 0xF9F8FC) }
    /// The thread, and the X on someone who has died. Red belongs to the boards alone.
    var red = NSColor(name: "BoardRed") { $0.isDark ? NSColor(rgb: 0xE8695E) : NSColor(rgb: 0xC0392F) }
    var ink = NSColor(name: "BoardInk") { look in
        look.isDark ? NSColor(rgb: look.isHighContrast ? 0xF2F0F7 : 0xA9A5B5) : NSColor(rgb: look.isHighContrast ? 0x2A2833 : 0x6B6778)
    }
    var corner: CGFloat = 12
    /// Around what is picked, in points of the view.
    var ring: CGFloat = 2.5
    var ringGap: CGFloat = 2

    func color(_ color: BoardThread.Style.Color) -> NSColor {
        switch color {
        case .red: red
        case .ink: ink
        case .own(let color): color
        }
    }
}

/// The colours of one card. Whatever the colour of its kind, the words on it can be read.
struct CardColors {
    let face: NSColor
    let ink: NSColor
    /// For the kind and the line below the name.
    let quiet: NSColor
    let edge: NSColor

    init(_ color: NSColor, in look: BoardLook, _ appearance: NSAppearance) {
        self.init(color, isDeep: appearance.isDark && look.darkCards == .deep, isHighContrast: appearance.isHighContrast)
    }

    /// - Parameter isDeep: light words on a deep shade, and not dark ones on the colour as it is.
    init(_ color: NSColor, isDeep: Bool, isHighContrast: Bool) {
        var color = color.usingColorSpace(.sRGB) ?? .gray
        color = color.withAlphaComponent(1)
        let hue = color.hueComponent, strength = color.saturationComponent
        var face = isDeep ? NSColor(hue: hue, saturation: min(strength * 1.9, 0.6), brightness: 0.36, alpha: 1) : color
        let ink = isDeep
            ? NSColor(hue: hue, saturation: min(strength * 0.3, 0.12), brightness: 0.97, alpha: 1)
            : NSColor(hue: hue, saturation: min(strength * 2.4, 0.6), brightness: 0.2, alpha: 1)
        // A colour of the author's own may be too dark for dark words, or too light for light ones.
        let clear: Double = isHighContrast ? 9 : 7
        for _ in 0..<40 where Self.contrast(face, ink) < clear { face = face.mixed(with: isDeep ? .black : .white, 0.08) }
        var quiet = ink
        for part in stride(from: 0.34, to: 0, by: -0.04) {
            quiet = ink.mixed(with: face, part)
            if Self.contrast(face, quiet) >= (isHighContrast ? 7 : 4.5) { break }
            quiet = ink
        }
        self.face = face
        self.ink = ink
        self.quiet = quiet
        edge = isHighContrast ? ink : isDeep ? ink.withAlphaComponent(0.16) : ink.withAlphaComponent(0.14)
    }

    static func contrast(_ one: NSColor, _ other: NSColor) -> Double {
        let values = [one, other].map { color in
            let color = color.usingColorSpace(.sRGB) ?? .gray
            func light(_ value: CGFloat) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
            return 0.2126 * light(color.redComponent) + 0.7152 * light(color.greenComponent) + 0.0722 * light(color.blueComponent)
        }.sorted()
        return (values[1] + 0.05) / (values[0] + 0.05)
    }
}

extension NSColor {
    convenience init(rgb: UInt32) {
        self.init(
            srgbRed: CGFloat(rgb >> 16 & 0xFF) / 255, green: CGFloat(rgb >> 8 & 0xFF) / 255, blue: CGFloat(rgb & 0xFF) / 255, alpha: 1
        )
    }

    fileprivate func mixed(with other: NSColor, _ part: CGFloat) -> NSColor {
        blended(withFraction: part, of: other.usingColorSpace(.sRGB) ?? other) ?? self
    }
}

extension NSAppearance {
    private var closest: Name? {
        bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
    }
    var isDark: Bool { closest == .darkAqua || closest == .accessibilityHighContrastDarkAqua }
    /// The setting is asked too: a look by one of those names is an ordinary one while the setting is off (macOS 27).
    var isHighContrast: Bool {
        if NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast { return true }
        return closest == .accessibilityHighContrastAqua || closest == .accessibilityHighContrastDarkAqua
    }
}
