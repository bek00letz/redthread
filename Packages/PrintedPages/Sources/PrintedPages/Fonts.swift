import CoreText
import Foundation
import ProjectModel

/// Finds the fonts of a design and turns set text into what Core Text draws. Belongs to one run and one thread.
final class Fonts {
    private let design: PageDesign
    /// The first font of the design that is on this Mac.
    private let name: String
    private var known: [SetText.Look: CTFont] = [:]
    private var drawsSmallCapitals: [String: Bool] = [:]

    init(_ design: PageDesign) {
        self.design = design
        name = ([design.font] + design.otherFonts).first(where: Self.isHere) ?? design.font
    }

    /// Core Text gives another font without a word if there is none by a name.
    static func isHere(_ name: String) -> Bool { CTFontCopyPostScriptName(CTFontCreateWithName(name as CFString, 12, nil)) as String == name }

    var isMissing: Bool { name != design.font || !Self.isHere(name) }
    /// The font the pages are set in, with its version. Another version can break lines elsewhere.
    var used: String {
        let font = CTFontCreateWithName(name as CFString, 12, nil)
        return "\(CTFontCopyPostScriptName(font)) \(CTFontCopyName(font, kCTFontVersionNameKey) as String? ?? "")"
    }

    func font(_ look: SetText.Look) -> CTFont {
        var look = look
        // These are drawn, and make no other font.
        (look.isUnderlined, look.isStruck, look.tracking) = (false, false, 0)
        if let font = known[look] { return font }
        var traits: CTFontSymbolicTraits = []
        if look.isBold { traits.insert(.traitBold) }
        if look.isItalic { traits.insert(.traitItalic) }
        let size = look.shift == 0 ? look.size : look.size * 0.64
        var font = CTFontCreateWithName(name as CFString, size, nil)
        if !traits.isEmpty { font = CTFontCreateCopyWithSymbolicTraits(font, size, nil, traits, traits) ?? font }
        var features: [[CFString: Any]] = []
        if design.hasOldFigures, look.shift == 0 { features.append([kCTFontOpenTypeFeatureTag: "onum", kCTFontOpenTypeFeatureValue: 1]) }
        if look.isSmallCapitals { features.append([kCTFontOpenTypeFeatureTag: "smcp", kCTFontOpenTypeFeatureValue: 1]) }
        // Letters this font lacks come from the same fonts on every Mac, not from what its owner's languages suggest.
        let others = ([design.font] + design.otherFonts).filter { $0 != name } + Self.fonts(for: look.language)
        let descriptor = CTFontDescriptorCreateWithAttributes([
            kCTFontFeatureSettingsAttribute: features,
            kCTFontCascadeListAttribute: others.map { CTFontDescriptorCreateWithNameAndSize($0 as CFString, size) },
        ] as CFDictionary)
        font = CTFontCreateCopyWithAttributes(font, size, nil, descriptor)
        known[look] = font
        return font
    }

    /// Chinese and Japanese share many signs and draw them differently.
    private static func fonts(for language: LanguageTag) -> [String] {
        let all = ["HiraMinProN-W3", "STSongti-SC-Regular", "STSongti-TC-Regular", "AppleMyungjo"], tag = Locale.Language(identifier: language.name.string)
        let first: String? = switch tag.languageCode?.identifier {
        case "zh": Locale.Language(identifier: tag.maximalIdentifier).script?.identifier == "Hant" ? all[2] : all[1]
        case "ko": all[3]
        default: nil
        }
        return (first.map { [$0] } ?? []) + all.filter { $0 != first }
    }

    private func hasSmallCapitals(_ look: SetText.Look) -> Bool {
        let font = font(look), name = CTFontCopyPostScriptName(font) as String
        if let known = drawsSmallCapitals[name] { return known }
        let features = CTFontCopyFeatures(font) as? [[String: Any]] ?? []
        let has = features.contains { feature in
            let choices = feature[kCTFontFeatureTypeSelectorsKey as String] as? [[String: Any]] ?? []
            return ([feature] + choices).contains { $0[kCTFontOpenTypeFeatureTag as String] as? String == "smcp" }
        }
        drawsSmallCapitals[name] = has
        return has
    }

    // MARK: Attributed text

    func attributed(_ text: SetText) -> NSAttributedString {
        let result = NSMutableAttributedString(string: text.letters)
        for run in text.runs {
            let range = NSRange(run.range), look = run.look
            var attributes: [NSAttributedString.Key: Any] = [
                .init(kCTFontAttributeName as String): font(look),
                .init(kCTLanguageAttributeName as String): look.language.name.string,
            ]
            if look.tracking != 0 { attributes[.init(kCTKernAttributeName as String)] = look.tracking }
            if look.isUnderlined { attributes[.init(kCTUnderlineStyleAttributeName as String)] = CTUnderlineStyle.single.rawValue }
            if look.isStruck { attributes[Self.struck] = true }
            if look.shift != 0 { attributes[.init(kCTBaselineOffsetAttributeName as String)] = look.size * (look.shift > 0 ? 0.33 : -0.14) }
            result.addAttributes(attributes, range: range)
            if look.isSmallCapitals, !hasSmallCapitals(look) { drawSmallCapitals(result, range, look) }
        }
        if text.isRightToLeft {
            var direction = CTWritingDirection.rightToLeft
            let style = withUnsafePointer(to: &direction) { pointer in
                var setting = CTParagraphStyleSetting(spec: .baseWritingDirection, valueSize: MemoryLayout<CTWritingDirection>.size, value: pointer)
                return CTParagraphStyleCreate(&setting, 1)
            }
            result.addAttribute(.init(kCTParagraphStyleAttributeName as String), value: style, range: NSRange(location: 0, length: result.length))
        }
        return result
    }

    static let struck = NSAttributedString.Key("PrintedPagesStruck")

    /// Capitals, smaller, where the font has no small ones of its own.
    private func drawSmallCapitals(_ text: NSMutableAttributedString, _ range: NSRange, _ look: SetText.Look) {
        var small = look
        small.size *= 0.8
        small.isSmallCapitals = false
        var position = range.location
        for letter in (text.string as NSString).substring(with: range) {
            let own = String(letter), capital = own.uppercased(), length = own.utf16.count
            // Every letter keeps its place, so one that turns into two stays small.
            if capital != own, capital.utf16.count == length {
                let place = NSRange(location: position, length: length)
                text.replaceCharacters(in: place, with: capital)
                text.addAttribute(.init(kCTFontAttributeName as String), value: font(small), range: place)
            }
            position += length
        }
    }

    // MARK: One line

    /// - Parameter stretch: added after everything that may give way, so that the line ends where it should.
    func line(_ text: NSAttributedString, _ line: SetLine) -> CTLine {
        let piece = NSMutableAttributedString(attributedString: text.attributedSubstring(from: NSRange(line.range)))
        if line.endsInHyphen, piece.length > 0 {
            var attributes = piece.attributes(at: piece.length - 1, effectiveRange: nil)
            attributes[.init(kCTKernAttributeName as String)] = nil
            // A letter from another font would bring that font's hyphen.
            piece.append(NSAttributedString(string: "-", attributes: attributes))
        }
        if line.stretch != 0 {
            let letters = piece.string as NSString, kern = NSAttributedString.Key(kCTKernAttributeName as String)
            for index in 0..<max(0, letters.length - 1) where Self.givesWay(letters.character(at: index)) {
                let own = piece.attribute(kern, at: index, effectiveRange: nil) as? Double ?? 0
                piece.addAttribute(kern, value: own + line.stretch, range: NSRange(location: index, length: 1))
            }
        }
        return CTLineCreateWithAttributedString(piece)
    }

    static func width(_ line: CTLine) -> Double { CTLineGetTypographicBounds(line, nil, nil, nil) }

    /// Whether space may be added after it: between words, and between signs that are written without spaces.
    static func givesWay(_ unit: UInt16) -> Bool {
        switch unit {
        case 0x20, 0xA0, 0x2E80...0x9FFF, 0xF900...0xFAFF, 0xFF00...0xFFEF: true
        default: false
        }
    }
}
