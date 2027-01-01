import AppKit
import ProjectModel

/// The app's set of colours to choose from, for labels and for kinds alike. The project saves the name.
public enum Pastel: String, CaseIterable, Sendable {
    case butter, peach, rose, lavender, sky, mint, pistachio, sand

    fileprivate var value: UInt32 {
        switch self {
        case .butter: 0xF3E3AE
        case .peach: 0xF3D2BD
        case .rose: 0xF2C9D4
        case .lavender: 0xCDC2F2
        case .sky: 0xC3DCEF
        case .mint: 0xC2E3DA
        case .pistachio: 0xD3E4C0
        case .sand: 0xE2D8C8
        }
    }

    public var name: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    public var choice: KindColor { .palette(ExactString(rawValue)) }

    /// The colour the fewest labels have, so the first one that is still free. `min` takes the earliest of equals.
    public static func forNew(beside labels: [SceneLabel]) -> KindColor {
        let worn = Dictionary(labels.map { ($0.color, 1) }, uniquingKeysWith: +)
        return allCases.map(\.choice).min { worn[$0, default: 0] < worn[$1, default: 0] } ?? lavender.choice
    }
}

extension KindColor {
    /// The colour as it was chosen. One that only a newer version knows is a plain grey here, and is saved untouched.
    public var chosen: NSColor {
        let grey: UInt32 = 0x9A97A3
        switch self {
        case .palette(let name): return NSColor(hex: Pastel(rawValue: name.string)?.value ?? grey)
        case .custom(let color):
            return NSColor(hex: UInt32(color.red) << 16 | UInt32(color.green) << 8 | UInt32(color.blue))
        case .unknown: return NSColor(hex: grey)
        }
    }

    /// The colour as a small mark. The pastels are too pale for one, so it gets more colour, and as dark or as light
    /// as it takes to be seen. That holds for the author's own colours too, whatever they are.
    /// - Parameter background: what the mark is on, as it looks now.
    public func mark(on background: NSColor, isHighContrast: Bool = false) -> NSColor {
        var tone = Tone(chosen)
        let behind = Tone.luminance(of: background)
        let isLight = behind > 0.18
        tone.chroma = min(tone.chroma * (isLight ? 2.4 : 1.4), max(tone.chroma, 0.14))
        return tone.standingOut(from: behind, by: isHighContrast ? 4.5 : 3, darker: isLight).color
    }
}

extension KindColor.CustomColor {
    public init(_ color: NSColor) {
        let color = color.usingColorSpace(.sRGB) ?? .gray
        func byte(_ part: CGFloat) -> UInt8 { UInt8((min(max(part, 0), 1) * 255).rounded()) }
        self.init(red: byte(color.redComponent), green: byte(color.greenComponent), blue: byte(color.blueComponent))
    }
}

extension NSColor {
    public convenience init(hex: UInt32) {
        func part(_ shift: UInt32) -> CGFloat { CGFloat((hex >> shift) & 0xFF) / 255 }
        self.init(srgbRed: part(16), green: part(8), blue: part(0), alpha: 1)
    }
}

/// A colour by lightness, strength and hue the way eyes see them (OKLCH), so that making it darker keeps its hue.
private struct Tone {
    var lightness: Double
    var chroma: Double
    let hue: Double

    init(_ color: NSColor) {
        let (red, green, blue) = Self.linear(color)
        let l = cbrt(0.4122214708 * red + 0.5363325363 * green + 0.0514459929 * blue)
        let m = cbrt(0.2119034982 * red + 0.6806995451 * green + 0.1073969566 * blue)
        let s = cbrt(0.0883024619 * red + 0.2817188376 * green + 0.6299787005 * blue)
        lightness = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let b = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        (chroma, hue) = (hypot(a, b), atan2(b, a))
    }

    private func linear(_ chroma: Double) -> [Double] {
        let a = chroma * cos(hue), b = chroma * sin(hue)
        let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)
        return [
            4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s,
        ]
    }

    /// As strong as a screen can show it.
    var color: NSColor {
        var low = 0.0, high = chroma
        func fits(_ chroma: Double) -> Bool { linear(chroma).allSatisfy { (-0.0005...1.0005).contains($0) } }
        if fits(high) { low = high } else {
            for _ in 0..<16 {
                let middle = (low + high) / 2
                if fits(middle) { low = middle } else { high = middle }
            }
        }
        let parts = linear(low).map { value -> CGFloat in
            let value = min(max(value, 0), 1)
            return value <= 0.0031308 ? 12.92 * value : 1.055 * pow(value, 1 / 2.4) - 0.055
        }
        return NSColor(srgbRed: parts[0], green: parts[1], blue: parts[2], alpha: 1)
    }

    /// The nearest lightness at which it stands out enough.
    func standingOut(from behind: Double, by contrast: Double, darker: Bool) -> Tone {
        func isEnough(_ tone: Tone) -> Bool {
            let own = Self.luminance(of: tone.color)
            return (max(own, behind) + 0.05) / (min(own, behind) + 0.05) >= contrast && (own < behind) == darker
        }
        if isEnough(self) { return self }
        var best = self, near = lightness, far = darker ? 0.0 : 1.0
        best.lightness = far
        for _ in 0..<20 {
            var tone = self
            tone.lightness = (near + far) / 2
            if isEnough(tone) { (best, far) = (tone, tone.lightness) } else { near = tone.lightness }
        }
        return best
    }

    private static func linear(_ color: NSColor) -> (Double, Double, Double) {
        let color = color.usingColorSpace(.sRGB) ?? .gray
        func part(_ value: CGFloat) -> Double {
            let value = Double(value)
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return (part(color.redComponent), part(color.greenComponent), part(color.blueComponent))
    }

    static func luminance(of color: NSColor) -> Double {
        let (red, green, blue) = linear(color)
        return 0.2126 * red + 0.7152 * green + 0.0722 * blue
    }
}
