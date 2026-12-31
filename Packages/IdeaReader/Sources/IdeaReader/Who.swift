import NaturalLanguage

/// Plain rules about who is somebody, and which words stand for the same one. The lists know English and French.
extension Told {
    private static let nobody: Set<String> = [
        "nobody", "no one", "noone", "someone", "somebody", "anyone", "anybody", "everyone", "everybody", "something", "anything", "everything", "nothing", "people", "others",
        "i", "me", "you", "he", "him", "she", "her", "it", "we", "us", "they", "them", "story", "the story", "idea", "the idea", "reader", "the reader",
        "personne", "quelque chose", "rien", "tout", "quelqu un", "tout le monde", "on", "je", "tu", "il", "elle", "nous", "vous", "ils", "elles", "l histoire", "histoire",
    ]
    private static let determiners: Set<String> = [
        "the", "a", "an", "this", "that", "my", "his", "her", "its", "our", "your", "their", "some", "another",
        "le", "la", "les", "l", "un", "une", "mon", "ma", "son", "sa", "leur", "ce", "cet", "cette",
    ]
    private static let calls: Set<String> = ["is", "was", "called", "named"]
    private static let selves: Set<String> = ["you", "we", "i"], being: Set<String> = ["am", "are", "was", "were"]
    private static let formWords: Set<String> = ["act", "acts", "scenes", "parts", "chapters", "set", "sets", "actors"]
    private static let counts: Set<String> = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
    /// "I want it to feel warm" is the author talking about the idea, and "I burned the bread" is not.
    private static let wishes: Set<String> = [
        "want", "wanted", "d", "m", "think", "see", "imagine", "guess", "hope", "love", "like", "mean", "don", "know", "need",
        "veux", "voudrais", "pense", "vois", "imagine", "espère", "aime", "sais",
    ].reduce(into: []) { $0.insert(plain($1)) }
    private static let concrete: Set<String> = ["he", "she", "i", "we", "il", "elle", "je", "nous"]

    /// "Nobody" is no person, and neither is the kid in "when you were a kid".
    func isSomebody(_ range: Range<String.Index>) -> Bool {
        let own = words.indices.filter { range.contains(words[$0].range.lowerBound) }
        guard var before = own.first, !Self.nobody.contains(own.map { words[$0].plain }.joined(separator: " ")) else { return false }
        while before > 0, Self.determiners.contains(words[before - 1].plain) { before -= 1 }
        return !(before > 1 && Self.being.contains(words[before - 1].plain) && Self.selves.contains(words[before - 2].plain))
    }

    /// Whether these words hold a name and not only a description. "Her granddaughter" does not.
    func isName(_ range: Range<String.Index>) -> Bool {
        let own = words.filter { range.contains($0.range.lowerBound) }
        return own.drop { Self.determiners.contains($0.plain) }.contains { text[$0.range].first!.isUppercase }
    }

    enum Beside { case together, comma }

    /// "Her granddaughter Pim" and "a baker called Pim" are one. "A baker, Pim" may be two.
    func beside(_ one: Range<String.Index>, _ other: Range<String.Index>) -> Beside? {
        let (one, other) = one.lowerBound < other.lowerBound ? (one, other) : (other, one)
        guard one.upperBound < other.lowerBound else { return nil }
        let between = text[one.upperBound..<other.lowerBound], said = Self.words(in: String(between)).map(\.plain)
        if between == " " { return .together }
        // In "two sisters, Imke and Dorrit" the first words are not Imke.
        let isCounted = words.lastIndex { $0.range.upperBound <= one.lowerBound }.map { Self.counts.contains(words[$0].plain) } ?? false
        if between == ", " { return isCounted ? nil : .comma }
        let isCalled = said.allSatisfy(Self.calls.contains) && (said.contains("called") || said.contains("named"))
        return isCalled && between.allSatisfy { $0.isLetter || $0 == " " } ? .together : nil
    }

    /// "Two acts, one room" says how the piece is built. Nothing happens in that sentence.
    func isAboutTheForm(_ piece: Int) -> Bool {
        func endsSentence(_ piece: Int) -> Bool { said(piece).last.map { ".!?…".contains($0) } ?? false }
        var first = piece, last = piece
        while first > 0, !endsSentence(first - 1) { first -= 1 }
        while last + 1 < pieces.count, !endsSentence(last) { last += 1 }
        let opening = words.filter { (first...last).contains($0.piece) }.prefix(5)
        return zip(opening, opening.dropFirst()).contains { Self.counts.contains($0.plain) && Self.formWords.contains($1.plain) }
    }

    /// "Lots of weather" and "short chapters" say what something is like. Without a verb nothing happens. The Mac's own
    /// word tagger knows verbs well, also misspelled ones. It is no help with people: it takes "Quiet" for a name.
    func pieceHasVerb() -> [Bool] {
        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        tagger.string = text
        return pieces.map { piece in
            var hasVerb = false
            tagger.enumerateTags(in: piece, unit: .word, scheme: .lexicalClass, options: [.omitWhitespace, .omitPunctuation]) { tag, _ in
                hasVerb = tag == .verb
                return !hasVerb
            }
            return hasVerb
        }
    }

    func hasSomebodyIn(_ pieces: Set<Int>) -> Bool {
        words.indices.contains { index in
            guard pieces.contains(words[index].piece), Self.concrete.contains(words[index].plain) else { return false }
            let isAuthor = ["i", "je"].contains(words[index].plain)
            return !isAuthor || index + 1 == words.count || !Self.wishes.contains(words[index + 1].plain)
        }
    }
}
