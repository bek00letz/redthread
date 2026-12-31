import Foundation
import NaturalLanguage
import ProjectModel
import Synchronization

/// Tells people from places, and nouns from verbs. The tests bring their own, so they don't depend on the Mac.
///
/// Every question about the kind of a word goes through here. **Without word data for a language nothing is dropped
/// and nothing is claimed:** ask `hasWordData` first, and say so when it hasn't.
public protocol WordTagger: AnyObject {
    /// The kind of name or the class of the word at a UTF-16 position. Nil if it can't say.
    func tag(at position: Int, in text: String, _ scheme: NLTagScheme, language: String) -> NLTag?
}

/// The Mac's own. Its data comes with macOS for some languages, and may be missing for others. It gives no error then,
/// only answers that say nothing or are wrong.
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

/// A word whose kind is known. The only way to find out whether a tagger has data for a language: a Mac without it
/// may call every word "other", and in some languages every word a noun.
public struct KnownWord: Sendable {
    public var sentence: String
    public var word: String
    public var tag: NLTag

    public init(_ sentence: String, _ word: String, _ tag: NLTag) { (self.sentence, self.word, self.tag) = (sentence, word, tag) }

    /// By the first part of the language tag. A language that isn't here counts as one without word data.
    public static let table: [String: [KnownWord]] = [
        "en": [
            .init("Paris is small.", "Paris", .placeName), .init("“No,” said Peter.", "Peter", .personalName),
            .init("The boy walked slowly.", "The", .determiner), .init("The boy walked slowly.", "boy", .noun), .init("The boy walked slowly.", "walked", .verb),
        ],
        "fr": sentence("Le garçon marchait lentement.", noun: "garçon", verb: "marchait"),
        "de": sentence("Der Junge ging langsam nach Hause.", noun: "Junge", verb: "ging"),
        "es": sentence("El niño caminaba lentamente.", noun: "niño", verb: "caminaba"),
        "it": sentence("Il ragazzo camminava lentamente.", noun: "ragazzo", verb: "camminava"),
        "pt": sentence("O menino andava devagar.", noun: "menino", verb: "andava"),
    ]

    /// Whether the Mac tells names from other words, asked the same way. Its data for that comes apart from the rest.
    public static let names: [String: [KnownWord]] = [
        "en": [.init("Paris is small.", "Paris", .placeName), .init("“No,” said Peter.", "Peter", .personalName)],
        "fr": [.init("Elle habite à Paris avec Pierre.", "Paris", .placeName), .init("Elle habite à Paris avec Pierre.", "Pierre", .personalName)],
        "de": [.init("Sie wohnt in Berlin bei Peter.", "Berlin", .placeName), .init("Sie wohnt in Berlin bei Peter.", "Peter", .personalName)],
        "es": [.init("Ella vive en Madrid con Pedro.", "Madrid", .placeName), .init("Ella vive en Madrid con Pedro.", "Pedro", .personalName)],
        "it": [.init("Lei vive a Roma con Pietro.", "Roma", .placeName), .init("Lei vive a Roma con Pietro.", "Pietro", .personalName)],
        "pt": [.init("Ela mora em Lisboa com Pedro.", "Lisboa", .placeName), .init("Ela mora em Lisboa com Pedro.", "Pedro", .personalName)],
        "ru": [.init("Она живёт в Москве с Петром.", "Москве", .placeName)],
        "tr": [.init("Ahmet Ankara'da yaşıyor.", "Ahmet", .personalName)],
    ]

    private static func sentence(_ text: String, noun: String, verb: String) -> [KnownWord] {
        [.init(text, noun, .noun), .init(text, verb, .verb)]
    }
}

extension WordTagger {
    /// Whether it knows this language, by the answers to questions whose answer is known. Not knowing any such
    /// question counts as no.
    public func hasWordData(_ language: String, asking known: [KnownWord]? = nil) -> Bool {
        let known = known ?? KnownWord.table[language] ?? []
        return !known.isEmpty && known.allSatisfy { known in
            let scheme: NLTagScheme = [.personalName, .placeName, .organizationName].contains(known.tag) ? .nameType : .lexicalClass
            guard let place = known.sentence.range(of: known.word) else { return false }
            return tag(at: place.lowerBound.utf16Offset(in: known.sentence), in: known.sentence, scheme, language: language) == known.tag
        }
    }

    /// Where each word of one class begins. Nil without word data, which is not the same as none.
    public func words(_ wanted: NLTag, in text: String, language: String) -> [Int]? {
        guard hasWordData(language) else { return nil }
        var found: [Int] = []
        text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: [.byWords, .substringNotRequired]) { _, range, _, _ in
            let position = range.lowerBound.utf16Offset(in: text)
            if self.tag(at: position, in: text, .lexicalClass, language: language) == wanted { found.append(position) }
        }
        return found
    }
}

/// Classes of words in paragraphs that were read before, so that only a changed paragraph costs the tagger anything.
/// In memory only, and never more than the last reading needed.
final class KnownClasses: Sendable {
    private struct Place: Hashable { var position: Int; var text: String }
    private let last = Mutex<[WorldID: [Place: NLTag?]]>([:])

    /// The classes of the words at these places. Give all of one paragraph together.
    func classes(at places: [(position: Int, text: String)], in world: WorldID, language: String) -> [NLTag?] {
        let old = last.withLock { $0[world] ?? [:] }, tagger = MacTagger()
        var now: [Place: NLTag?] = [:]
        let result = places.map { place in
            let key = Place(position: place.position, text: place.text)
            let tag = old[key] ?? tagger.tag(at: place.position, in: place.text, .lexicalClass, language: language)
            now[key] = .some(tag)
            return tag
        }
        last.withLock { [now] in $0[world] = now }
        return result
    }
}
