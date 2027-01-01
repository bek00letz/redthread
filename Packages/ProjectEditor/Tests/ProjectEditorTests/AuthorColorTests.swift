import AppKit
import InventedText
import ProjectModel
import Testing
@testable import ProjectEditor

@Suite("The author's colours")
struct AuthorColorTests {
    private static let backgrounds: [UInt32] = [0xF6F4FC, 0x27252F, 0xCDC2F2, 0xFFFFFF, 0x1E1E1E, 0x0A66D9, 0x000000]

    private func color(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    private func luminance(_ color: NSColor) -> Double {
        func part(_ value: CGFloat) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        let color = color.usingColorSpace(.sRGB)!
        return 0.2126 * part(color.redComponent) + 0.7152 * part(color.greenComponent) + 0.0722 * part(color.blueComponent)
    }

    private func contrast(_ one: NSColor, _ other: NSColor) -> Double {
        let values = [luminance(one), luminance(other)].sorted()
        return (values[1] + 0.05) / (values[0] + 0.05)
    }

    @Test("New labels take every colour once before any comes again, and leave out what the author gave away")
    func forNew() {
        var labels: [SceneLabel] = []
        func add(_ color: KindColor) { labels.append(SceneLabel(id: LabelID(UUID()), name: "A label", color: color)) }
        for round in 1...3 {
            for _ in Pastel.allCases { add(Pastel.forNew(beside: labels)) }
            #expect(Pastel.allCases.allSatisfy { pastel in labels.count { $0.color == pastel.choice } == round })
        }
        labels = []
        add(Pastel.butter.choice)
        #expect(Pastel.forNew(beside: labels) == Pastel.peach.choice)
    }

    @Test("Every colour, also the author's own and one from a newer version, can be seen as a mark on everything it stands on")
    func marks() {
        var dice = InventedText.Dice(4)
        func byte() -> UInt8 { UInt8.random(in: 0...255, using: &dice) }
        let own = (0..<300).map { _ in KindColor.custom(.init(red: byte(), green: byte(), blue: byte())) }
        for choice in Pastel.allCases.map(\.choice) + own + [.palette("not yet known"), .unknown(.null)] {
            for hex in Self.backgrounds {
                #expect(contrast(choice.mark(on: color(hex)), color(hex)) >= 2.95, "\(choice) on \(String(hex, radix: 16))")
                #expect(contrast(choice.mark(on: color(hex), isHighContrast: true), color(hex)) >= 4.4, "\(choice) on \(String(hex, radix: 16))")
            }
        }
    }

    @Test("A colour that can be seen as it is keeps its hue, and the color panel gives back what it was given")
    func faithful() {
        let green = KindColor.CustomColor(red: 0x1E, green: 0x7A, blue: 0x3C)
        #expect(KindColor.CustomColor(KindColor.custom(green).chosen) == green)
        let mark = KindColor.custom(green).mark(on: .white).usingColorSpace(.sRGB)!
        #expect(mark.greenComponent > mark.redComponent && mark.greenComponent > mark.blueComponent)
    }
}
