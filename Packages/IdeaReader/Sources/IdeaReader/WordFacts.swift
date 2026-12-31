import Foundation
import NaturalLanguage

/// What this Mac knows about the words of a text.
public struct WordFacts: Codable, Hashable, Sendable {
    /// Nil when it cannot be told, as with a few words.
    public var language: String?
    /// Where each verb begins, in UTF-16 units. Nil when this Mac cannot tell the verbs of this language.
    public var verbs: [Int]?
    public init(language: String?, verbs: [Int]?) { (self.language, self.verbs) = (language, verbs) }
}

/// Says what kind of words a text has. Macs differ in this, so the tests use answers recorded on one.
public protocol WordReader: Sendable {
    func facts(about text: String) -> WordFacts
}

/// The Mac's own word tagger. It has data for some languages only. macOS fetches the data when it wants to, so
/// two Macs with the same system may differ.
public struct MacWords: WordReader {
    public init() {}

    /// Nil where a few words are too little to tell by.
    public static func language(of text: String) -> NLLanguage? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let best = recognizer.languageHypotheses(withMaximum: 1).first, best.value > 0.6 else { return nil }
        return best.key
    }

    public func facts(about text: String) -> WordFacts {
        guard let language = Self.language(of: text) else { return WordFacts(language: nil, verbs: nil) }
        let whole = text.startIndex..<text.endIndex
        guard NLTagger.availableTagSchemes(for: .word, language: language).contains(.lexicalClass) else {
            return WordFacts(language: language.rawValue, verbs: nil)
        }
        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        tagger.string = text
        tagger.setLanguage(language, range: whole)
        var verbs: [Int] = [], knowsWords = false
        tagger.enumerateTags(in: whole, unit: .word, scheme: .lexicalClass, options: [.omitWhitespace, .omitPunctuation]) { tag, range in
            if tag == .verb { verbs.append(range.lowerBound.utf16Offset(in: text)) }
            if let tag, tag != .otherWord { knowsWords = true }
            return true
        }
        // Without its data the tagger still answers, but calls every word "other".
        return WordFacts(language: language.rawValue, verbs: knowsWords ? verbs : nil)
    }
}
