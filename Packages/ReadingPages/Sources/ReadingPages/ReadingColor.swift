import AppKit
import ProjectEditor

enum ReadingColor {
    /// What the pages lie on.
    static let ground = NSColor(name: "ReadingGround") { NSColor(hex: $0.isDark ? 0x18171B : 0xE9E7EF) }
    /// How much a white page is dimmed at night, with everything on it.
    static func shade(_ appearance: NSAppearance) -> CGFloat { appearance.isDark ? 0.14 : 0 }
    static func shadow(_ appearance: NSAppearance) -> Float { appearance.isDark ? 0.5 : 0.17 }
}
