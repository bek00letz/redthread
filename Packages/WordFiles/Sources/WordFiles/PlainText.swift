import Foundation

/// The words of a file that is nothing but text. Such a file doesn't say how its letters are written, so that is found out here.
///
/// UTF-8 and the wide kinds have rules that other letters hardly ever keep by chance. So one broken place in such a file is a
/// broken place, and everything else is read as it was meant. Older files have one sign for each letter and no rules. For
/// those the way is taken in which the fewest words come out wrong, such as "cafŽ" or "itÕs".
struct PlainText {
    /// Stands where something couldn't be read.
    static let broken: Unicode.Scalar = "\u{FFFD}"

    let text: String
    /// The way of writing was only the likeliest.
    let isGuessed: Bool

    /// - Returns: nil if it is no text.
    init?(_ data: Data) {
        let bytes = [UInt8](data)
        if let (kind, skipped) = Self.signed(bytes) ?? Self.unsigned(bytes) {
            guard let text = Self.read(bytes[skipped...], kind) else { return nil }
            (self.text, isGuessed) = (text, false)
        } else if let text = Self.utf8(bytes) {
            (self.text, isGuessed) = (Self.withoutZeros(text), false)
        } else {
            (text, isGuessed) = (Self.withoutZeros(Self.older(data)), true)
        }
    }

    /// Plain text holds none, so one that is there is damage.
    private static func withoutZeros(_ text: String) -> String {
        guard text.unicodeScalars.contains("\0") else { return text }
        var result = String.UnicodeScalarView()
        for letter in text.unicodeScalars { result.append(letter == "\0" ? broken : letter) }
        return String(result)
    }

    // MARK: Kinds with rules

    private struct Wide {
        var bytes: Int
        var isBigFirst: Bool
    }

    /// Two or four bytes for a letter, and a sign for it at the beginning.
    private static func signed(_ bytes: [UInt8]) -> (Wide, skipped: Int)? {
        // The sign for four bytes begins like the one for two.
        for (sign, kind) in [
            ([0xFF, 0xFE, 0, 0], Wide(bytes: 4, isBigFirst: false)), ([0, 0, 0xFE, 0xFF], Wide(bytes: 4, isBigFirst: true)),
            ([0xFF, 0xFE], Wide(bytes: 2, isBigFirst: false)), ([0xFE, 0xFF], Wide(bytes: 2, isBigFirst: true)),
        ] as [([UInt8], Wide)] where bytes.starts(with: sign) { return (kind, sign.count) }
        return nil
    }

    /// The same without the sign. Such a file has many zeros, always in the same place.
    private static func unsigned(_ bytes: [UInt8]) -> (Wide, skipped: Int)? {
        let zeros = bytes.count { $0 == 0 }
        guard zeros > 0 else { return nil }
        // A few among ordinary letters are damage.
        if zeros * 50 < bytes.count {
            let ordinary = bytes.count { $0 == 0x20 || (0x41...0x5A).contains($0) || (0x61...0x7A).contains($0) }
            if ordinary * 2 > bytes.count || utf8(bytes) != nil { return nil }
        }
        // Two letters of two bytes, taken for one of four, are far beyond the last one there is.
        for isBigFirst in [false, true] {
            let kind = Wide(bytes: 4, isBigFirst: isBigFirst), units = units(of: bytes[...], kind)
            if units.count(where: { $0 > 0 && $0 < 0x10000 }) * 2 > units.count { return (kind, 0) }
        }
        // A to Z and the space have their zero first if the larger byte comes first.
        let first = stride(from: 0, to: bytes.count, by: 2).count { bytes[$0] == 0 }
        return (Wide(bytes: 2, isBigFirst: first * 2 > zeros), 0)
    }

    private static func units(of bytes: ArraySlice<UInt8>, _ kind: Wide) -> [UInt32] {
        stride(from: bytes.startIndex, to: bytes.endIndex - kind.bytes + 1, by: kind.bytes).map { start in
            (0..<kind.bytes).reduce(0) { $0 | UInt32(bytes[start + $1]) << (8 * (kind.isBigFirst ? kind.bytes - 1 - $1 : $1)) }
        }
    }

    private static func read(_ bytes: ArraySlice<UInt8>, _ kind: Wide) -> String? {
        let units = units(of: bytes, kind)
        // Plain text holds no zero.
        if units.contains(0) { return nil }
        // Nor many signs that nobody can see. That is a picture, or something else for machines.
        if units.count(where: { $0 < 9 || (14..<32).contains($0) }) * 10 > units.count { return nil }
        var scalars = String.UnicodeScalarView()
        if kind.bytes == 4 { scalars.append(contentsOf: units.map { Unicode.Scalar($0) ?? broken }) } else {
            scalars = String(decoding: units.map { UInt16($0) }, as: UTF16.self).unicodeScalars
        }
        // The last letter was cut off.
        if bytes.count % kind.bytes > 0 { scalars.append(broken) }
        return String(scalars)
    }

    /// - Returns: nil if more is broken than whole. Then it is something else.
    private static func utf8(_ bytes: [UInt8]) -> String? {
        var text = String.UnicodeScalarView(), whole = 0, damaged = 0
        var parser = Unicode.UTF8.ForwardParser(), rest = bytes[(bytes.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0)...].makeIterator()
        reading: while true {
            switch parser.parseScalar(from: &rest) {
            case .valid(let letter):
                if letter.count > 1 { whole += 1 }
                text.append(Unicode.UTF8.decode(letter))
            case .error:
                damaged += 1
                text.append(broken)
            case .emptyInput: break reading
            }
        }
        return damaged == 0 || whole >= damaged ? String(text) : nil
    }

    // MARK: Older files

    private static func older(_ data: Data) -> String {
        let sample = sample(data)
        func named(_ name: CFStringEncodings) -> String.Encoding { .init(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(name.rawValue))) }
        // The system knows many more ways, but hardly any of an old Mac.
        let asked = [.windowsCP1252, .windowsCP1250, .windowsCP1251, .windowsCP1253, .windowsCP1254, .shiftJIS, named(.GB_18030_2000), named(.big5), named(.EUC_KR)]
        let found = NSString.stringEncoding(for: sample, encodingOptions: [
            .suggestedEncodingsKey: asked.map(\.rawValue), .useOnlySuggestedEncodingsKey: true, .allowLossyKey: false,
        ], convertedString: nil, usedLossyConversion: nil)
        let system = found == 0 ? [] : [String.Encoding(rawValue: found)]
        // Only an old Mac ended its lines like this.
        let isOldMac = data.contains(0x0D) && !data.contains(0x0A)
        let ways = (isOldMac ? [.macOSRoman] + system + [.windowsCP1252] : system + [.windowsCP1252, .macOSRoman]) + [.windowsCP1251, named(.macCentralEurRoman), named(.macCyrillic)]
        var best: (way: String.Encoding, wrong: Int)?
        for way in ways {
            guard let text = decode(sample, way) else { continue }
            let wrong = wrongPlaces(in: text)
            if best.map({ wrong * 2 < $0.wrong }) ?? true { best = (way, wrong) }
        }
        return best.flatMap { decode(data, $0.way) } ?? decode(data, .windowsCP1252) ?? ""
    }

    /// The lines with something to go by, and not more of them than it takes.
    private static func sample(_ data: Data) -> Data {
        var result = Data()
        for line in data.split(whereSeparator: { $0 == 0x0A || $0 == 0x0D }) where line.contains(where: { $0 >= 0x80 }) {
            // Not cut in the middle of a letter of two bytes.
            result += (line.count > 4096 ? Data(line.prefix(4096).reversed().drop { $0 >= 0x40 }.reversed()) : line) + [0x0A]
            if result.count > 1 << 16 { break }
        }
        return result
    }

    private static func decode(_ data: Data, _ way: String.Encoding) -> String? {
        // One byte for each letter. Some stand for none, and the system then reads nothing at all.
        let letters = (0...255).map { String(data: Data([UInt8($0)]), encoding: way)?.unicodeScalars.first }
        guard letters[0x80...].count(where: { $0 != nil }) > 64, letters[0xC0...].allSatisfy({ $0 != nil }) else { return String(data: data, encoding: way) }
        var text = String.UnicodeScalarView()
        for byte in data { text.append(letters[Int(byte)] ?? broken) }
        return String(text)
    }

    private enum Kind { case none, sign, small, capital, other }

    private static func kind(_ letter: Unicode.Scalar?) -> Kind {
        guard let letter else { return .none }
        // ƒ ª º µ stand for something, and not for a sound. Nobody uses the letters of half a width for words.
        if ["\u{192}", "\u{AA}", "\u{BA}", "\u{B5}"].contains(letter) || (0xFF61...0xFF9F).contains(letter.value) { return .sign }
        return switch letter.properties.generalCategory {
        case .lowercaseLetter: .small
        case .uppercaseLetter, .titlecaseLetter: .capital
        case .otherLetter, .nonspacingMark, .spacingMark: .other
        case .spaceSeparator, .lineSeparator, .paragraphSeparator, .control: .none
        default: .sign
        }
    }

    /// Signs that do stand between two letters, before the first one of a word, and behind the last one.
    private static let inWords: Set<Unicode.Scalar> = ["’", "‘", "–", "—", "…", "·", "\u{AD}"]
    private static let beforeWords: Set<Unicode.Scalar> = ["“", "”", "„", "«", "»", "‹", "›", "‚", "¿", "¡", "§", "©", "•", "†", "‡"]
    private static let behindWords: Set<Unicode.Scalar> = ["“", "”", "«", "»", "‹", "›", "™", "®", "°", "²", "³", "¹"]

    /// Places that hardly anybody would write: a sign inside a word, a capital behind a small letter, a letter right behind a
    /// comma, letters of two scripts side by side.
    static func wrongPlaces(in text: String) -> Int {
        func isLatin(_ letter: Unicode.Scalar) -> Bool { letter.value < 0x250 || (0x1E00...0x1EFF).contains(letter.value) }
        var wrong = 0, run = 0
        let letters = Array(text.unicodeScalars)
        for (index, letter) in letters.enumerated() {
            guard !letter.isASCII else {
                run = 0
                continue
            }
            let before = index > 0 ? letters[index - 1] : nil, after = index + 1 < letters.count ? letters[index + 1] : nil
            let own = kind(letter), left = kind(before), right = kind(after)
            let beside = [(before, left), (after, right)].filter { ![.none, .sign].contains($0.1) }.compactMap(\.0)
            if letter == broken || letter.properties.generalCategory == .control || (0xFF61...0xFF9F).contains(letter.value) { wrong += 1 }
            if own == .none || own == .sign {
                run = 0
                let isBehind = ![.none, .sign].contains(left), isBefore = ![.none, .sign].contains(right)
                if own == .none || inWords.contains(letter) { continue }
                if isBehind && isBefore || isBehind && !behindWords.contains(letter) || isBefore && !beforeWords.contains(letter) { wrong += 1 }
                continue
            }
            // Three letters with accents in a row.
            run = isLatin(letter) ? run + 1 : 0
            if run > 2 { wrong += 1 }
            if own == .capital && left == .small || own == .small && right == .capital { wrong += 1 }
            if let before, [",", ".", "!", "?", ";"].contains(before), index > 1, letters[index - 2].properties.isAlphabetic { wrong += 1 }
            if beside.contains(where: { isLatin($0) != isLatin(letter) }) { wrong += 1 }
        }
        return wrong
    }
}

extension WordReport {
    /// Says what couldn't be read, and where it stands.
    mutating func add(lettersOf file: PlainText, in paragraphs: [DraftParagraph]) {
        if file.isGuessed { add(.guessedLetters) }
        let count = file.text.unicodeScalars.count { $0 == PlainText.broken }
        guard count > 0 else { return }
        var places: [Item] = []
        for (index, paragraph) in paragraphs.enumerated() where paragraph.block.plain.unicodeScalars.contains(PlainText.broken) {
            places.append(Item(place: Place(paragraph: index)))
        }
        add(.brokenLetters, count: count, items: places)
    }
}
