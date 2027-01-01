/// Which words around a name are not the name, in the languages of a book. Reading and renaming go by the same.
public struct NameWords: Hashable, Sendable {
    /// "Mrs.", "Uncle", "Captain"
    public private(set) var titles: Set<String>
    /// "Old", "little": said of somebody, often to tell them from another with the same name.
    public private(set) var telling: Set<String>
    /// "Poor", "dear"
    public private(set) var fond: Set<String>
    /// "The elder"
    private(set) var endings: Set<String>
    /// "Wardens of the North", "Duke of Vell": one name whose words are no names, whoever or whatever has it. The memory finds
    /// these in the book.
    private(set) var wholes: Set<String> = []

    /// Those of any book, and of books in these languages.
    public init(in languages: some Sequence<String> = []) {
        let all = [TitleWords.anywhere] + languages.compactMap(TitleWords.of)
        titles = all.reduce(into: []) { $0.formUnion($1.all) }
        telling = all.reduce(into: []) { $0.formUnion($1.telling) }
        fond = all.reduce(into: []) { $0.formUnion($1.fond) }
        endings = all.reduce(into: []) { $0.formUnion($1.endings) }
    }

    mutating func formUnion(_ other: NameWords) {
        titles.formUnion(other.titles)
        telling.formUnion(other.telling)
        fond.formUnion(other.fond)
        endings.formUnion(other.endings)
        wholes.formUnion(other.wholes)
    }

    mutating func note(whole words: [String]) { wholes.insert(Self.key(words)) }

    /// Whether these words are one name that can't be taken apart.
    func isWhole(_ words: [String]) -> Bool { !wholes.isEmpty && words.count > 2 && wholes.contains(Self.key(words)) }

    private static func key(_ words: [String]) -> String { words.joined(separator: " ").lowercased().replacing("'", with: "\u{2019}") }

    /// Whether the word only says something of whoever has the name after it. Somebody may be called that as well, as Arthur
    /// Young is, so it says nothing of a word that stands alone.
    public func describes(_ word: String) -> Bool { telling.contains(NameParts.plain(word)) || fond.contains(NameParts.plain(word)) }
}

/// A name and the words around it: "poor old Mrs. Marta Vance, the elder" is "poor old Mrs." and "Marta Vance" and "the elder".
public struct NameParts: Hashable, Sendable {
    public var before: [String] = []
    /// The name itself. Empty where there is none, as in "Mother" or "the captain".
    public var name: [String] = []
    /// "Jr.", "the elder"
    public var after: [String] = []
    /// Those before the name that are titles, in lower case: "mrs".
    public var titles: [String] = []

    /// How it is compared with the words that are known.
    static func plain(_ word: String) -> String { word.lowercased().filter { $0.isLetter || $0 == "\u{2019}" } }

    public init(_ name: String, _ known: NameWords) { self.init(name.split(whereSeparator: \.isWhitespace).map(String.init), known) }

    public init(_ words: [String], _ known: NameWords) {
        if known.isWhole(words) {
            name = [words.joined(separator: " ")]
            // "Duke of Vell": that the Duke is he is known all the same.
            if let joint = words.firstIndex(where: { $0.first!.isLowercase }), joint > 0, known.titles.contains(Self.plain(words[joint - 1])) { titles = [Self.plain(words[joint - 1])] }
            return
        }
        var rest = words[...]
        // A word that describes needs somebody to describe. A title may be all there is.
        while let first = rest.first {
            let isTitle = known.titles.contains(Self.plain(first))
            guard isTitle || rest.count > 1 && known.describes(first) else { break }
            if isTitle { titles.append(Self.plain(first)) }
            before.append(rest.removeFirst())
        }
        if rest.count > 1, LanguageRules.suffixes.contains(Self.plain(rest.last!)) {
            after = [rest.removeLast()]
        } else if let count = [1, 2].first(where: { rest.count > $0 && known.endings.contains(rest.suffix($0).map(Self.plain).joined(separator: " ")) }) {
            after = Array(rest.suffix(count))
            rest.removeLast(count)
        }
        name = Array(rest)
        // "Marta Vance, Jr."
        if !after.isEmpty, let last = name.last, last.count > 1, last.hasSuffix(",") { name[name.count - 1].removeLast() }
    }

    /// The name alone, as one line.
    public var text: String { name.joined(separator: " ") }

    /// The family's name with what belongs to it: "van Dell". Nil if there is only one word.
    public var family: String? {
        guard name.count > 1 else { return nil }
        let from = name.indices.dropFirst().first { name[$0].first!.isLowercase } ?? name.count - 1
        return name[from...].joined(separator: " ")
    }

    /// Whether both are the same name, whatever stands around it and with whatever capitals.
    public func isSameName(as other: NameParts) -> Bool { !name.isEmpty && name.map { $0.lowercased() } == other.name.map { $0.lowercased() } }
}
