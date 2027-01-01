import NaturalLanguage
import ProjectModel

/// Names in a text that another text doesn't have. For whoever must not bring anybody new into the book.
public enum StrangeNames {
    /// Rather one too many: whoever asks leaves the text out then.
    /// - Parameters:
    ///   - given: whatever is in here is known.
    ///   - names: everybody and every place in the book, as they are written.
    public static func find(in text: String, given: String, names: Set<String>, language: LanguageTag) -> [String] {
        let code = String(language.description.lowercased().prefix { $0 != "-" && $0 != "_" }), rules = NameLanguage.of(code)
        // "The Lantern" makes no name of "The", and "Old Ruk" none of "Old".
        let small = rules.never.union(rules.articles).union(rules.describing).union(rules.of).union(rules.and)
        let given = Set(Words.read(given).map { $0.key.lowercased() }), known = Set(names.flatMap { Words.read($0).filter(\.isCapitalised).map(\.key) })
        let tagger = MacTagger(), hasNames = tagger.hasWordData(code, asking: KnownWord.names[code] ?? [])
        let words = Words.read(text)
        return words.indices.filter { index in
            let word = words[index], lower = word.key.lowercased()
            if given.contains(lower) || small.contains(lower) { return false }
            if known.contains(word.key) { return true }
            guard word.isLikeName else { return false }
            // Where every word has a capital it says nothing, so there only what the Mac takes for a name counts.
            if !rules.nounsHaveCapitals, !word.opensSentence(after: index > 0 ? words[index - 1] : nil) { return true }
            guard hasNames, let tag = tagger.tag(at: word.range.lowerBound, in: text, .nameType, language: code) else { return false }
            return [.personalName, .placeName, .organizationName].contains(tag)
        }.map { words[$0].key }
    }
}
