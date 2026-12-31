import Foundation
import NaturalLanguage
import StoryMemory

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

/// What the Mac's own word tagger says, asked as every other part of the app asks it (`WordTagger`).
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
        guard let language = Self.language(of: text)?.rawValue else { return WordFacts(language: nil, verbs: nil) }
        return WordFacts(language: language, verbs: MacTagger().words(.verb, in: text, language: language))
    }
}
