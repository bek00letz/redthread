import Foundation

/// Words of a book that no dictionary has to know: its names, and whatever its author spells like that on purpose. This is the
/// one rule for the forms in which such a word can stand in a sentence. From "Fenn" it knows "Fenn’s", "the Fenns", "the Fenns’"
/// and "FENN", but not "fenn", which may be a slip.
///
/// A word that is asked for is led back to one that is known. So nothing has to list every form, and a book with many names
/// costs no more than one with few.
public struct OwnWords: Hashable, Sendable {
    public let words: Set<String>
    /// The same by how they are looked up: with one kind of apostrophe, and in capitals.
    private let plain: [String: Set<String>], inCapitals: [String: Set<String>]

    /// - Parameter words: words, or names of several, each of whose words then counts by itself.
    public init(_ words: some Sequence<String>) {
        let all: Set<String> = words.reduce(into: []) { all, name in
            all.insert(name)
            all.formUnion(name.split(whereSeparator: \.isWhitespace).map(String.init))
        }
        self.words = all
        plain = Dictionary(grouping: all, by: Self.plain).mapValues(Set.init)
        inCapitals = Dictionary(grouping: all) { Self.plain($0).uppercased() }.mapValues(Set.init)
    }

    public func contains(_ written: String) -> Bool { !known(as: written).isEmpty }

    /// The known words this is a form of. Mostly one, but "Jones" is itself and may be more than one Jone.
    public func known(as written: String) -> Set<String> {
        guard !words.isEmpty else { return [] }
        let whole = known(asOne: written)
        guard whole.isEmpty else { return whole }
        // "The Fenn-Vosk wedding": every one of them has to be known.
        let parts = written.split(omittingEmptySubsequences: false) { "-\u{2010}\u{2011}".contains($0) }.map { known(asOne: String($0)) }
        return parts.count < 2 || parts.contains([]) ? [] : parts.reduce(into: []) { $0.formUnion($1) }
    }

    private func known(asOne written: String) -> Set<String> {
        let written = Self.plain(written), stem = Self.withoutEnding(written)
        return [written, stem].reduce(into: []) { found, word in
            for one in [word] + Self.singulars(of: word) { found.formUnion(known(exactly: one)) }
        }
    }

    /// The word as it stands, at the start of a sentence, or in capitals, as on a sign or in a script.
    private func known(exactly word: String) -> Set<String> {
        if let found = plain[word] ?? plain[word.prefix(1).lowercased() + word.dropFirst()] { return found }
        guard word.count > 1, word == word.uppercased() else { return [] }
        return inCapitals[word] ?? []
    }

    private static func plain(_ word: String) -> String { word.replacing("\u{2019}", with: "'") }

    // MARK: Forms

    /// "Ilse's", and "Ilse'll", "Ilse'd" and the like in speech.
    public static let endings: Set<String> = ["s", "ll", "d", "ve", "re", "m"]

    /// The word without what an apostrophe adds to it, whichever apostrophe it is: "Ilse" for "Ilse’s", "James" for "James'".
    public static func withoutEnding(_ word: String) -> String {
        guard let mark = word.lastIndex(where: { $0 == "'" || $0 == "\u{2019}" }), mark != word.startIndex else { return word }
        let stem = String(word[..<mark]), ending = word[word.index(after: mark)...].lowercased()
        return endings.contains(ending) || ending.isEmpty && stem.lowercased().hasSuffix("s") ? stem : word
    }

    /// "Fenn" for "Fenns", and "Jones" for "Joneses". Names keep their letters: "the Kennedys".
    private static func singulars(of word: String) -> [String] {
        let small = word.lowercased()
        guard small.hasSuffix("s"), word.count > 2 else { return [] }
        let short = String(word.dropLast()), hisses = { (word: String) in ["s", "x", "z", "sh"].contains { word.hasSuffix($0) } }
        var found = hisses(String(small.dropLast())) ? [] : [short]
        if small.hasSuffix("es") {
            let stem = String(small.dropLast(2))
            if hisses(stem) || stem.hasSuffix("ch") { found.append(String(word.dropLast(2))) }
        }
        return found
    }
}

extension Project {
    /// The words the author told the spelling check to ignore, in this book and on any Mac.
    public var wordsSpelledRight: Set<String> {
        decisions.reduce(into: []) { if $1.kind == .spelledRight { $0.formUnion($1.names.map(\.string)) } }
    }

    /// Says that a word is right as it is. What an apostrophe adds to it says nothing about the word, so it is left out.
    public mutating func setSpelledRight(_ word: String, ids: inout IdentityMaker) {
        let word = OwnWords.withoutEnding(word.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !word.isEmpty, !OwnWords(wordsSpelledRight).contains(word) else { return }
        addDecision(.spelledRight, names: [ExactString(word)], ids: &ids)
    }

    /// Takes back everything that makes this word right, in whatever form it stands there.
    public mutating func takeBackSpelledRight(_ written: String) {
        let words = OwnWords(wordsSpelledRight).known(as: written)
        decisions.removeAll { $0.kind == .spelledRight && $0.names.contains { words.contains($0.string) } }
    }
}
