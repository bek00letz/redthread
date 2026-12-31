import AppKit

/// The colours of one row of the sidebar: its words, and what they stand on. Both come from here, so they always
/// belong together. Every colour is solid, because AppKit paints a selection of its own behind the app's.
@MainActor
public struct RowLook {
    public enum Words: CaseIterable, Sendable { case heading, title, scene }
    public enum Place: CaseIterable, Sendable {
        case list
        /// The author is there, and writes.
        case chosen
        /// The same row, while the arrow keys move through the list.
        case chosenWithKeyboard
    }

    public let words: NSColor
    /// A sign beside the words, such as that of a chapter without text.
    public let sign: NSColor
    public let background: NSColor
    /// Whether AppKit should draw its own parts, such as the arrow, for a strong colour.
    public let isStrong: Bool

    public init(_ words: Words, _ place: Place, in appearance: NSAppearance) {
        self.init(words, place, in: appearance, usesOwnAccent: PageColor.chosenAccent(in: appearance) == nil)
    }

    init(_ words: Words, _ place: Place, in appearance: NSAppearance, usesOwnAccent: Bool) {
        isStrong = place == .chosenWithKeyboard && !usesOwnAccent
        switch place {
        case .list:
            background = Self.tint
            self.words = words == .title ? .labelColor : Self.quiet
            sign = Self.quiet
        case .chosen:
            background = usesOwnAccent ? Self.resting : .unemphasizedSelectedContentBackgroundColor
            // The quiet colour is for the tint. Here it would be hard to read.
            self.words = .labelColor
            sign = .labelColor
        case .chosenWithKeyboard:
            background = usesOwnAccent ? Self.accent : .selectedContentBackgroundColor
            // White never goes on lavender.
            self.words = usesOwnAccent ? Self.onAccent : .alternateSelectedControlTextColor
            sign = self.words
        }
    }

    /// The sidebar itself.
    public static let tint = color("SidebarTint", 0xF6F4FC, dark: 0x27252F)

    /// Quieter than a chapter, and still easy to read on the tint. The system's secondary colour is not.
    public static let quiet = NSColor(name: "SidebarQuiet") { appearance in
        if appearance.isHighContrast { return .labelColor }
        return NSColor(hex: appearance.isDark ? 0xB4B0C0 : 0x625E70)
    }

    private static let accent = NSColor(hex: 0xCDC2F2), onAccent = NSColor(hex: 0x33265F)
    /// While the author writes, the row only says where they are, so it steps back.
    private static let resting = color("SidebarResting", 0xD5CEEC, dark: 0x686376, darkContrast: 0x4C485A)

    private static func color(_ name: String, _ light: UInt32, dark: UInt32, darkContrast: UInt32? = nil) -> NSColor {
        // Whoever draws asks for it, on any thread.
        NSColor(name: name) { @Sendable appearance in
            guard appearance.isDark else { return NSColor(hex: light) }
            return NSColor(hex: appearance.isHighContrast ? darkContrast ?? dark : dark)
        }
    }
}
