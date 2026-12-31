import NaturalLanguage

/// Tells people from places, and nouns from verbs. The tests bring their own, so they don't depend on the Mac.
public protocol WordTagger: AnyObject {
    /// The kind of name or the class of the word at a UTF-16 position. Nil if it can't say.
    func tag(at position: Int, in text: String, _ scheme: NLTagScheme, language: String) -> NLTag?
}

/// The Mac's own. Its data comes with macOS for some languages, and may be missing for others. It gives no error then,
/// only answers that say nothing, so ask it something with a known answer first (`RenameLanguage.knownAnswers`).
public final class MacTagger: WordTagger {
    // `tagHypotheses` would say how sure it is, but crashes far into a long paragraph on macOS 27.
    private let tagger = NLTagger(tagSchemes: [.lexicalClass, .nameType])

    public init() {}

    public func tag(at position: Int, in text: String, _ scheme: NLTagScheme, language: String) -> NLTag? {
        if tagger.string != text {
            tagger.string = text
            tagger.setLanguage(NLLanguage(language), range: text.startIndex..<text.endIndex)
        }
        return tagger.tag(at: String.Index(utf16Offset: position, in: text), unit: .word, scheme: scheme).0
    }
}
