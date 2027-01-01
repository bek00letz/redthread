import Foundation

/// What the name of a font says about its letters. Some programs write italics down as another font, such as
/// "HelveticaNeue-LightItalic", and say nothing else. The font itself need not be on this Mac.
struct Typeface: Hashable, Sendable {
    var isItalic = false
    var isBold = false

    init() {}

    init(_ name: String?) {
        guard let name else { return }
        let words = name.split { !$0.isLetter }
        let plain = words.map { $0.lowercased() }
        isItalic = plain.contains { word in ["italic", "oblique", "kursiv"].contains(where: word.hasSuffix) }
            // Adobe's way of saying it: "MinionPro-BoldIt".
            || (name.contains("-") && words.count > 1 && words.last?.hasSuffix("It") == true)
        isBold = plain.contains { $0.hasSuffix("bold") || $0.hasSuffix("bolditalic") || $0.hasSuffix("boldoblique") }
            || (isItalic && words.last?.hasSuffix("BoldIt") == true)
    }

    /// A font every Mac has, with the same look.
    var onEveryMac: String {
        switch (isBold, isItalic) {
        case (true, true): "Helvetica-BoldOblique"
        case (true, false): "Helvetica-Bold"
        case (false, true): "Helvetica-Oblique"
        case (false, false): "Helvetica"
        }
    }
}
