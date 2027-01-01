import Foundation

/// What the author looks for.
public struct FindQuery: Hashable, Sendable {
    public var words: String
    /// "tide" then doesn't find "Tide".
    public var matchesCase: Bool
    /// "tide" then doesn't find "tides".
    public var wholeWords: Bool

    public init(_ words: String = "", matchesCase: Bool = false, wholeWords: Bool = false) {
        self.words = words
        self.matchesCase = matchesCase
        self.wholeWords = wholeWords
    }

    /// Everywhere a name stands: as it is written, and not as part of another word.
    public static func name(_ name: String) -> Self { Self(name, matchesCase: true, wholeWords: true) }

    /// Nothing is typed that could be found.
    public var isEmpty: Bool { FindPattern(self).isEmpty }
}

/// A letter the way find compares it. What differs only in how it is written is the same here: capitals (kept beside it),
/// curly and straight quotation marks, spaces that don't break, and an accent typed as one character or as two.
struct FindLetter {
    /// Without case and accents.
    var plain: UInt32
    /// With its case, still without accents.
    var cased: UInt32
    /// Nought without any, so that "e" can find "é" and "é" does not find "e".
    var accents: UInt64 = 0
    /// Whether a character begins with it. Nothing is ever found that ends in the middle of one.
    var begins = false
    var kind = Kind.other

    enum Kind: UInt8 {
        case other
        /// Part of a word.
        case word
        /// The same, in a script that leaves no space between words. Only a dictionary knows where one ends there.
        case unspaced
    }

    /// Stands for a footnote or a picture. No words are ever equal to it.
    static let element: UInt32 = .max
}

/// Turns characters into letters to compare.
struct FindLetters {
    /// In Turkish and Azerbaijani "I" is the capital of "ı", and "İ" that of "i".
    let isDotted: Bool
    private var known: [Unicode.Scalar: [FindLetter]] = [:]

    init(isDotted: Bool) { self.isDotted = isDotted }

    static func isDotted(_ language: String) -> Bool {
        let main = language.prefix { $0 != "-" && $0 != "_" }.lowercased()
        return main == "tr" || main == "az"
    }

    /// Nothing for a character that can't be seen, such as a soft hyphen.
    mutating func letters(of character: Character) -> [FindLetter] {
        let scalars = character.unicodeScalars
        guard let first = scalars.first, scalars.index(after: scalars.startIndex) == scalars.endIndex else { return read(character) }
        if let letters = known[first] { return letters }
        let letters = read(character)
        known[first] = letters
        return letters
    }

    private func read(_ character: Character) -> [FindLetter] {
        var letters: [FindLetter] = []
        for scalar in String(character).decomposedStringWithCanonicalMapping.unicodeScalars {
            if Self.isUnseen(scalar) { continue }
            if Self.isAccent(scalar), let last = letters.last {
                var accent = scalar.value
                // Older files write the Romanian ș and ț with a cedilla.
                if accent == 0x327, [0x73, 0x74].contains(last.plain) { accent = 0x326 }
                letters[letters.count - 1].accents = Self.adding(accent, to: last.accents)
            } else {
                letters.append(Self.letter(scalar))
            }
        }
        if isDotted { for index in letters.indices { Self.dot(&letters[index]) } }
        if !letters.isEmpty { letters[0].begins = true }
        return letters
    }

    private static func dot(_ letter: inout FindLetter) {
        guard letter.cased == 0x49 else { return }
        if letter.accents == 0x307 {
            letter = FindLetter(plain: 0x69, cased: 0x130, kind: .word)
        } else {
            letter.plain = 0x131
        }
    }

    /// Up to three fit as they are, and a letter with more is rare enough for a sum.
    private static func adding(_ accent: UInt32, to accents: UInt64) -> UInt64 {
        accents >> 42 == 0 ? accents << 21 | UInt64(accent) : (accents &* 0x100_0000_01B3 ^ UInt64(accent)) | 1 << 63
    }

    private static func letter(_ scalar: Unicode.Scalar) -> FindLetter {
        switch scalar.value {
        case 0x22, 0x201C...0x201F: return FindLetter(plain: 0x22, cased: 0x22)
        case 0x27, 0x2018...0x201B, 0x2BC: return FindLetter(plain: 0x27, cased: 0x27)
        case 0x20, 0xA0, 0x2007, 0x202F: return FindLetter(plain: 0x20, cased: 0x20)
        case 0xFFFC: return FindLetter(plain: FindLetter.element, cased: FindLetter.element)
        default: break
        }
        let about = scalar.properties
        let isWord = about.isAlphabetic || about.numericType != nil || scalar == "_"
        return FindLetter(
            plain: withoutCase(scalar).value, cased: scalar.value,
            kind: !isWord ? .other : isUnspaced(scalar) ? .unspaced : .word
        )
    }

    /// Letter for letter: "ß" stays one letter, so looking for "Masse" never finds "Maße".
    private static func withoutCase(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
        // Its capital is the I of every other language, but it is a letter of its own.
        if scalar.value == 0x131 { return scalar }
        func single(_ text: String) -> Unicode.Scalar? { text.unicodeScalars.count == 1 ? text.unicodeScalars.first : nil }
        // Up and down again, because some letters have two small forms, such as σ and ς.
        let capital = single(scalar.properties.uppercaseMapping) ?? scalar
        return single(capital.properties.lowercaseMapping) ?? capital
    }

    /// Signs above and below a letter that can be left out when typing. Vowel signs of Indian scripts and the marks that
    /// make another letter in Japanese are no accents.
    private static func isAccent(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.canonicalCombiningClass.rawValue {
        case 10...36, 200...240: true
        default: false
        }
    }

    private static func isUnseen(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0xAD, 0x61C, 0x200E, 0x200F, 0x202A...0x202E, 0x2060, 0x2066...0x2069, 0xFE00...0xFE0F, 0xFEFF: true
        default: false
        }
    }

    private static func isUnspaced(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        // Thai, Lao, Burmese, Khmer, Japanese and Chinese.
        case 0xE00...0xEFF, 0x1000...0x109F, 0x1780...0x17FF, 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x3FFFF: true
        default: false
        }
    }
}

/// What the author typed, ready to be compared.
struct FindPattern {
    let query: FindQuery
    private let usual: [FindLetter], dotted: [FindLetter]

    init(_ query: FindQuery) {
        self.query = query
        func letters(_ isDotted: Bool) -> [FindLetter] {
            var reader = FindLetters(isDotted: isDotted)
            return query.words.flatMap { reader.letters(of: $0) }
        }
        let all = [letters(false), letters(true)].map { letters in
            // Whatever stands for a footnote can be pasted here, but it is no word to look for.
            letters.contains { $0.plain == FindLetter.element } ? [] : letters
        }
        (usual, dotted) = (all[0], all[1])
    }

    var isEmpty: Bool { usual.isEmpty }
    func letters(isDotted: Bool) -> [FindLetter] { isDotted ? dotted : usual }
}
