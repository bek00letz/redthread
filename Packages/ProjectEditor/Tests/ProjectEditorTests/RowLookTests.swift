import AppKit
import ProjectModel
import Testing
@testable import ProjectEditor

@Suite("The rows of the sidebar") @MainActor
struct RowLookTests {
    private static let looks: [NSAppearance.Name] = [
        .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
    ]

    /// As red, green and blue on a screen in that look. What can be seen through shows what is behind it.
    private func parts(_ color: NSColor, over behind: [Double]? = nil, _ look: NSAppearance) -> [Double] {
        var parts: [Double] = []
        look.performAsCurrentDrawingAppearance {
            guard let color = color.usingColorSpace(.sRGB) else { return }
            let alpha = Double(color.alphaComponent)
            parts = [color.redComponent, color.greenComponent, color.blueComponent].map(Double.init)
            if let behind { parts = zip(parts, behind).map { $0 * alpha + $1 * (1 - alpha) } } else { #expect(alpha == 1) }
        }
        return parts
    }

    private func contrast(_ one: [Double], _ other: [Double]) -> Double {
        let values = [one, other].map { parts in
            let light = parts.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * light[0] + 0.7152 * light[1] + 0.0722 * light[2]
        }.sorted()
        return (values[1] + 0.05) / (values[0] + 0.05)
    }

    @Test("Every row can be read, chosen or not, with the keyboard or without, light, dark and with more contrast")
    func readable() throws {
        for name in Self.looks {
            let look = try #require(NSAppearance(named: name))
            for place in RowLook.Place.allCases {
                for words in RowLook.Words.allCases {
                    for usesOwnAccent in [true, false] {
                        // The colours of a chosen row with the keyboard are the system's then, all of them.
                        if !usesOwnAccent, place == .chosenWithKeyboard { continue }
                        let row = RowLook(words, place, in: look, usesOwnAccent: usesOwnAccent)
                        let background = parts(row.background, look), what = "\(words), \(place), \(name.rawValue), own accent \(usesOwnAccent)"
                        #expect(contrast(parts(row.words, over: background, look), background) >= (look.isHighContrast ? 7 : 4.5), "\(what)")
                        #expect(contrast(parts(row.sign, over: background, look), background) >= 3, "\(what)")
                    }
                }
            }
        }
    }

    @Test("The mark of a label can be seen on every row")
    func marks() throws {
        for name in Self.looks {
            let look = try #require(NSAppearance(named: name))
            for place in RowLook.Place.allCases {
                let row = RowLook(.scene, place, in: look, usesOwnAccent: true)
                let background = parts(row.background, look)
                let behind = NSColor(srgbRed: background[0], green: background[1], blue: background[2], alpha: 1)
                for choice in Pastel.allCases.map(\.choice) {
                    let mark = parts(choice.mark(on: behind, isHighContrast: look.isHighContrast), look)
                    #expect(contrast(mark, background) >= 2.95, "\(choice), \(place), \(name.rawValue)")
                }
            }
        }
    }

    @Test("A chosen row stands out from the others, and more so with the keyboard")
    func chosen() throws {
        for name in Self.looks {
            let look = try #require(NSAppearance(named: name))
            let grounds = [RowLook.Place.list, .chosen, .chosenWithKeyboard].map {
                parts(RowLook(.title, $0, in: look, usesOwnAccent: true).background, look)
            }
            #expect(contrast(grounds[0], grounds[1]) > 1.25)
            #expect(contrast(grounds[0], grounds[2]) > contrast(grounds[0], grounds[1]))
        }
    }
}
