/// Where a stretch of the author's words may begin and end. The lists know English and French. In other languages
/// only punctuation is a break.
extension Told {
    private static let honorifics: Set<String> = [
        "mr", "mrs", "ms", "miss", "dr", "st", "prof", "sgt", "capt", "lt", "col", "gen", "rev", "sir", "madame", "mme", "mlle", "monsieur",
    ]
    /// What comes after one of these can stand alone.
    private static let joins: Set<String> = ["and", "but", "so", "then", "et", "mais", "puis", "alors"]
    /// Talk before the point. A title never begins with it.
    private static let fillers = joins.union(["oh", "ok", "okay", "yeah", "right", "well", "um", "uh", "anyway", "like", "bon", "ben"])
    /// A title may end before one of these, though the sentence goes on.
    private static let turns: Set<String> = [
        "because", "when", "while", "where", "who", "which", "that", "if", "until", "after", "before", "as",
        "in", "on", "at", "with", "without", "from", "for", "into", "by", "during", "behind", "under", "over",
        "parce", "quand", "où", "qui", "que", "si", "dans", "sur", "avec", "sans", "pour", "chez", "pendant",
    ].reduce(into: []) { $0.insert(plain($1)) }
    /// A title never ends with one of these.
    private static let weak = joins.union(turns).union([
        "the", "a", "an", "of", "to", "or", "my", "his", "its", "their", "our", "your", "her", "be",
        "le", "la", "les", "l", "un", "une", "des", "du", "de", "d", "son", "sa", "ses", "a",
    ])
    /// Said in the middle of a sentence. A title neither begins nor ends with one.
    private static let links: Set<String> = ["is", "are", "was", "were", "has", "had", "est", "sont"]
    private static let longest = 10

    /// A title in the author's words, and whether their sentence goes on after it.
    struct Title {
        var range: Range<String.Index>
        var goesOn: Bool
        var isOpening: Bool
    }

    /// The stretch between two natural breaks that comes closest to what the model wrote, or else the opening words.
    func title(like wanted: String, in pieces: Set<Int>) -> Title {
        let wanted = Self.words(in: wanted).map(\.plain).filter { $0.count > 2 }.prefix(8)
        var best: (count: Int, title: ClosedRange<Int>)?
        for start in words.indices where canBegin(start, in: pieces) {
            var next = wanted.startIndex, count = 0
            for end in run(from: start, in: pieces).prefix(Self.longest) {
                if let found = wanted[next...].firstIndex(where: { Self.isNearly($0, words[end].plain) }) { (count, next) = (count + 1, found + 1) }
                guard end > start, canEnd(end, in: pieces), count >= 2, count * 3 >= wanted.count else { continue }
                if count > best?.count ?? 0 || (count == best!.count && goesOn(after: best!.title.upperBound, in: pieces) && !goesOn(after: end, in: pieces)) {
                    best = (count, start...end)
                }
            }
        }
        if let best { return title(best.title, in: pieces, isOpening: false) }
        return opening(of: pieces)
    }

    func opening(of pieces: Set<Int>) -> Title {
        let own = words.indices.filter { pieces.contains(words[$0].piece) }
        guard let first = own.first(where: { canBegin($0, in: pieces) }) ?? own.first else {
            return Title(range: self.pieces[pieces.min()!], goesOn: false, isOpening: true)
        }
        let run = Array(run(from: first, in: pieces).prefix(Self.longest))
        // Up to a break if there is one in reach, otherwise a few words that do not end on a small one.
        var end = run.last { $0 >= first + 2 && canEnd($0, in: pieces) } ?? run[min(run.count, 6) - 1]
        while end > first, !isLast(end, in: pieces), Self.weak.union(Self.links).contains(words[end].plain) || isGlued(end + 1) { end -= 1 }
        while isGlued(end + 1) { end += 1 }
        return title(first...end, in: pieces, isOpening: true)
    }

    /// "Pell" is "Mr. Pell" where that was said.
    func withHonorific(_ range: Range<String.Index>) -> Range<String.Index> {
        guard let index = words.firstIndex(where: { $0.range.lowerBound == range.lowerBound }), index > 0,
              Self.honorifics.contains(words[index - 1].plain), isGlued(index) else { return range }
        return words[index - 1].range.lowerBound..<range.upperBound
    }

    private func title(_ run: ClosedRange<Int>, in pieces: Set<Int>, isOpening: Bool) -> Title {
        Title(range: words[run.lowerBound].range.lowerBound..<words[run.upperBound].range.upperBound,
              goesOn: goesOn(after: run.upperBound, in: pieces), isOpening: isOpening)
    }

    private func between(_ index: Int) -> Substring { text[words[index - 1].range.upperBound..<words[index].range.lowerBound] }

    /// Whether this word and the one before are one: "doesn't", "half-built", "Mr. Pell", "J. Pell".
    func isGlued(_ index: Int) -> Bool {
        guard index > 0, index < words.count else { return false }
        let between = between(index), before = words[index - 1]
        if !between.isEmpty, between.allSatisfy({ "'’-‑".contains($0) }) { return true }
        guard between == " " || between == ". ", text[before.range].first!.isUppercase else { return false }
        return Self.honorifics.contains(before.plain) || (before.plain.count == 1 && between == ". ")
    }

    private func breaks(before index: Int) -> Bool { !isGlued(index) && between(index).contains { !$0.isWhitespace } }

    /// The words from here to the end of the sentence, as long as they are in these pieces.
    private func run(from start: Int, in pieces: Set<Int>) -> [Int] {
        var run = [start]
        while let next = run.last.map({ $0 + 1 }), next < words.count, pieces.contains(words[next].piece),
              isGlued(next) || !between(next).contains(where: { ".!?…\n;".contains($0) }) { run.append(next) }
        return run
    }

    private func canBegin(_ index: Int, in pieces: Set<Int>) -> Bool {
        guard pieces.contains(words[index].piece), !isGlued(index), !Self.fillers.union(Self.links).contains(words[index].plain) else { return false }
        return index == 0 || !pieces.contains(words[index - 1].piece) || breaks(before: index) || Self.fillers.contains(words[index - 1].plain)
    }

    private func isLast(_ index: Int, in pieces: Set<Int>) -> Bool { index + 1 == words.count || breaks(before: index + 1) }

    private func canEnd(_ index: Int, in pieces: Set<Int>) -> Bool {
        if isLast(index, in: pieces) { return true }
        // "Finds her" may end there. "His" may not.
        guard !isGlued(index + 1), words[index].plain == "her" || !Self.weak.union(Self.links).contains(words[index].plain) else { return false }
        return Self.joins.contains(words[index + 1].plain) || Self.turns.contains(words[index + 1].plain)
    }

    private func goesOn(after index: Int, in pieces: Set<Int>) -> Bool {
        !isLast(index, in: pieces) && !Self.joins.contains(words[index + 1].plain)
    }
}
