import Foundation
import ProjectModel

/// One word of a paragraph, with its exact place. Every package that reads the text cuts it up this way.
public struct Word: Hashable, Sendable {
    /// Composed characters and one kind of apostrophe, so words compare however they were typed.
    public var key: String
    /// UTF-16 range without a possessive or contracted ending.
    public var range: Range<Int>
    /// Where the whole word ends, with that ending.
    public var end: Int
    /// The characters since the word before.
    public var gap: String
    /// Whether the ending is that of "Mara’s".
    var isPossessive = false

    var hasEnding: Bool { end != range.upperBound }
    public var isCapitalised: Bool { key.unicodeScalars.first.map(Word.isUpper) ?? false }
    public var isLowercase: Bool { key.unicodeScalars.first?.properties.isLowercase ?? false }
    var isShouted: Bool { key.count > 1 && key == key.uppercased() && key != key.lowercased() }
    var isNumber: Bool { key.unicodeScalars.allSatisfy { $0.properties.generalCategory == .decimalNumber } }

    /// "Dr." and initials, whose full stop does not end a sentence. "I" is a word, so it does.
    var isAbbreviation: Bool {
        LanguageRules.abbreviations.contains(key.lowercased()) || (key.count == 1 && isCapitalised && key != "I")
    }

    static func isUpper(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isUppercase || scalar.properties.generalCategory == .titlecaseLetter
    }

    /// As a line shows it that is all in capitals, such as the name above somebody's lines in a script. Whatever was typed with a
    /// capital is a name as it is.
    func shown(in capitals: Capitals) -> Word {
        guard isLowercase else { return self }
        var word = self
        word.key = capitals.of(key)
        return word
    }

    /// The word with a possessive ending, as in "Tanner’s Row". Other endings are left out.
    var whole: String { isPossessive ? key + "\u{2019}s" : key }

    /// Whether this word can continue a name that the word before began.
    /// - Parameter isOwned: "Row" also continues "Tanner’s".
    func continues(_ previous: Word, isOwned: Bool = false) -> Bool {
        guard !previous.hasEnding || isOwned && previous.isPossessive, !gap.isEmpty, !gap.contains("\u{2028}") else { return false }
        if gap.allSatisfy(\.isWhitespace) { return true }
        if ["-", "\u{2010}", "\u{2011}"].contains(gap) { return true }
        return gap.first == "." && previous.isAbbreviation && gap.dropFirst().allSatisfy(\.isWhitespace)
    }

    /// Written the way names are: a capital, and not all in capitals. "O’Brien" is one, "Don’t" and "C’était" are not.
    var isLikeName: Bool {
        guard isCapitalised, !isShouted, !key.contains(where: \.isNumber), key != "I" else { return false }
        guard let mark = key.firstIndex(of: "\u{2019}") else { return true }
        return key[key.index(after: mark)...].first?.isUppercase == true
    }

    /// Like `startsSentence`, and also after a bracket, a dash that opens a line, or a quotation mark of any kind.
    func opensSentence(after previous: Word?) -> Bool {
        startsSentence(after: previous) || gap.last.map { $0 == "'" || $0 == "(" || $0 == "[" || $0 == "—" && gap.dropLast().last != nil } == true
    }

    /// Whether a sentence or a line of speech begins here. When unsure, yes.
    func startsSentence(after previous: Word?) -> Bool {
        guard let previous else { return true }
        if gap.contains(where: { "“„«‘\"!?…:\u{2028}".contains($0) }) { return true }
        return gap.contains(".") && !previous.isAbbreviation
    }
}

public enum Words {
    public static func read(_ text: String) -> [Word] {
        let scalars = Array(text.unicodeScalars)
        var offsets = [0]
        offsets.reserveCapacity(scalars.count + 1)
        for scalar in scalars { offsets.append(offsets[offsets.count - 1] + UTF16.width(scalar)) }

        var words: [Word] = []
        var index = 0, gapStart = 0
        while index < scalars.count {
            guard isPart(scalars[index]) else {
                index += 1
                continue
            }
            var end = index + 1
            while end < scalars.count {
                if isPart(scalars[end]) {
                    end += 1
                } else if isApostrophe(scalars[end]), end + 1 < scalars.count, isPart(scalars[end + 1]) {
                    end += 2
                } else {
                    break
                }
            }
            var core = end
            if let mark = (index..<end).last(where: { isApostrophe(scalars[$0]) }), mark > index,
               LanguageRules.endings.contains(string(scalars[(mark + 1)..<end]).lowercased()) {
                core = mark
            }
            words.append(Word(
                key: string(scalars[index..<core]).precomposedStringWithCanonicalMapping,
                range: offsets[index]..<offsets[core], end: offsets[end], gap: string(scalars[gapStart..<index]),
                isPossessive: core < end && string(scalars[(core + 1)..<end]).lowercased() == "s"
            ))
            index = end
            gapStart = end
        }
        return words
    }

    private static func isPart(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .nonspacingMark, .spacingMark, .decimalNumber: true
        default: false
        }
    }

    private static func isApostrophe(_ scalar: Unicode.Scalar) -> Bool {
        scalar == "'" || scalar == "\u{2019}" || scalar == "\u{02BC}"
    }

    private static func string(_ scalars: ArraySlice<Unicode.Scalar>) -> String {
        var view = String.UnicodeScalarView()
        for scalar in scalars { view.append(isApostrophe(scalar) ? "\u{2019}" : scalar) }
        return String(view)
    }
}

extension String {
    /// The words at a UTF-16 range.
    public func words(at range: Range<Int>) -> String {
        let low = utf16.index(utf16.startIndex, offsetBy: min(range.lowerBound, utf16.count))
        let high = utf16.index(utf16.startIndex, offsetBy: min(range.upperBound, utf16.count))
        return String(self[low..<high])
    }

    var loweringFirst: String { prefix(1).lowercased() + dropFirst() }
    /// "MARA" as "Mara".
    var capitalised: String { prefix(1).uppercased() + dropFirst().lowercased() }
}

extension Character {
    var isQuote: Bool { "“”„‘’«»\"'".contains(self) }
}
