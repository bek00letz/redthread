import AppKit
import BoardSurface
import ProjectEditor

/// The colours of the lines beside the red one, each once for light and once for dark. Names and cards say who it is as well, so
/// nothing depends on telling them apart.
@MainActor
enum LineColors {
    private static let pairs: [(light: UInt32, dark: UInt32)] = [
        (0x3F74B5, 0x7FB0E6), (0x3F8550, 0x86C48F), (0xA87412, 0xDDB25E), (0x8A55B5, 0xC79AE8), (0x24848A, 0x6CC5C4), (0xB04E83, 0xE39BBE), (0x86654E, 0xC2A78F), (0x5F6B88, 0x9FAAC4),
    ]
    private static let ground = BoardLook().groundColor
    private static let full: [NSColor] = pairs.indices.map { index in
        pair(pairs[index], "Line\(index)")
    }
    private static let quiet: [NSColor] = full.indices.map { faded(full[$0], "QuietLine\($0)") }
    private static let quietRed = faded(BoardLook().red, "QuietRed")
    static let quietInk = faded(.labelColor, "QuietInk")

    // AppKit may ask for a colour on any thread, so what answers belongs to none.
    private nonisolated static func pair(_ pair: (light: UInt32, dark: UInt32), _ name: String) -> NSColor {
        NSColor(name: name) { @Sendable look in
            let color = rgb(look.isDark ? pair.dark : pair.light)
            return look.isHighContrast ? color.blended(withFraction: 0.3, of: look.isDark ? .white : .black) ?? color : color
        }
    }

    private nonisolated static func rgb(_ value: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat(value >> 16 & 0xFF) / 255, green: CGFloat(value >> 8 & 0xFF) / 255, blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }

    /// As if seen from further off. With more contrast it doesn't go as far back.
    private static func faded(_ color: NSColor, _ name: String) -> NSColor { faded(color, name, on: ground) }

    private nonisolated static func faded(_ color: NSColor, _ name: String, on ground: NSColor) -> NSColor {
        NSColor(name: name) { @Sendable look in
            var result = color
            look.performAsCurrentDrawingAppearance {
                guard let here = color.usingColorSpace(.sRGB), let back = ground.usingColorSpace(.sRGB) else { return }
                result = here.withAlphaComponent(1).blended(withFraction: look.isHighContrast ? 0.5 : 0.72, of: back) ?? here
            }
            return result
        }
    }

    /// - Parameter number: nil for the red line.
    static func color(_ number: Int?, isQuiet: Bool) -> BoardThread.Style.Color {
        guard let number else { return isQuiet ? .own(quietRed) : .red }
        return .own((isQuiet ? quiet : full)[number % pairs.count])
    }

    static func plain(_ number: Int?, isQuiet: Bool) -> NSColor {
        switch color(number, isQuiet: isQuiet) {
        case .own(let color): color
        case .red: BoardLook().red
        case .ink: BoardLook().ink
        }
    }
}
