import Foundation

/// What the author said, cut into numbered pieces. The pieces cover the whole text and never change it.
/// Everything a reading gives back is a range of this text, so no word in it can come from anywhere else.
public struct Told: Hashable, Sendable {
    public let text: String
    /// In the order they were said, without gaps or overlaps.
    public let pieces: [Range<String.Index>]
    let words: [Word]

    struct Word: Hashable, Sendable {
        var plain: String
        var range: Range<String.Index>
        var piece: Int
    }

    public init(_ text: String) {
        self.text = text
        let raw = Self.words(in: text)
        pieces = Self.cut(text, raw)
        var found: [Word] = [], piece = 0
        for (plain, range) in raw {
            while pieces[piece].upperBound <= range.lowerBound { piece += 1 }
            found.append(Word(plain: plain, range: range, piece: piece))
        }
        words = found
    }

    public func said(_ piece: Int) -> String {
        text[pieces[piece]].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func said(_ range: Range<String.Index>) -> String { String(text[range]) }

    /// The pieces as passages, joined where they were said in one go.
    public func passages(_ pieces: some Sequence<Int>) -> [String] {
        var runs: [ClosedRange<Int>] = []
        for piece in Set(pieces).sorted() {
            if let last = runs.last, last.upperBound + 1 == piece { runs[runs.count - 1] = last.lowerBound...piece } else { runs.append(piece...piece) }
        }
        return runs.map {
            text[self.pieces[$0.lowerBound].lowerBound..<self.pieces[$0.upperBound].upperBound]
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    // MARK: Finding words

    /// Every place these words were said, one after the other. Capitals, accents and punctuation don't matter.
    /// If they were not said exactly so, a small difference in spelling is allowed. What comes back is always
    /// the author's spelling.
    func places(of wanted: String, in allowed: Set<Int>? = nil) -> [Range<String.Index>] {
        let wanted = Self.words(in: wanted).map(\.plain)
        let exact = run(wanted, allowed, ==)
        return exact.isEmpty ? run(wanted, allowed, Self.isNearly) : exact
    }

    private func run(_ wanted: [String], _ allowed: Set<Int>?, _ same: (String, String) -> Bool) -> [Range<String.Index>] {
        guard !wanted.isEmpty, wanted.count <= words.count else { return [] }
        return (0...(words.count - wanted.count)).compactMap { start in
            let part = words[start..<(start + wanted.count)]
            guard allowed?.contains(part.first!.piece) ?? true, zip(part, wanted).allSatisfy({ same($0.plain, $1) }) else { return nil }
            return part.first!.range.lowerBound..<part.last!.range.upperBound
        }
    }

    private static let longestTitle = 8
    private static let negations: Set<String> = ["not", "t", "never", "no", "ne", "nicht", "kein", "keine", "non", "nunca"]

    /// The author's own phrase that comes closest to a title the model wrote. It is always one unbroken run of
    /// their words, so nothing can be turned around or left out in the middle. Nil if too little of it was said.
    func phrase(like title: String, in allowed: Set<Int>, atLeast least: Int = 2) -> Range<String.Index>? {
        let wanted = Self.words(in: title).map(\.plain).filter { $0.count > 2 }.prefix(Self.longestTitle)
        var best: (count: Int, run: ClosedRange<Int>)?
        for start in words.indices where allowed.contains(words[start].piece) {
            guard var next = wanted.firstIndex(where: { Self.isNearly($0, words[start].plain) }) else { continue }
            var count = 1, end = start
            next += 1
            for index in words.indices[(start + 1)...].prefix(Self.longestTitle - 1) {
                guard allowed.contains(words[index].piece) else { break }
                guard let found = wanted[next...].firstIndex(where: { Self.isNearly($0, words[index].plain) }) else { continue }
                (count, end, next) = (count + 1, index, found + 1)
            }
            if count > best?.count ?? 0 || (count == best!.count && end - start < best!.run.count - 1) { best = (count, start...end) }
        }
        guard let best, best.count >= least, best.count * 2 >= wanted.count else { return nil }
        var start = best.run.lowerBound
        // "Opens the letter" must not stand for "never opens the letter".
        while start > 0, Self.negations.contains(words[start - 1].plain) { start -= words[start - 1].plain == "t" && start > 1 ? 2 : 1 }
        return words[start].range.lowerBound..<words[best.run.upperBound].range.upperBound
    }

    func piece(at range: Range<String.Index>) -> Int { pieces.firstIndex { $0.contains(range.lowerBound) }! }

    /// The first words of a piece, for a title when there is nothing better.
    func opening(of piece: Int, words count: Int = 6) -> Range<String.Index> {
        let own = words.filter { $0.piece == piece }.prefix(count)
        guard let first = own.first, let last = own.last else { return pieces[piece] }
        return first.range.lowerBound..<last.range.upperBound
    }

    static func plain(_ text: some StringProtocol) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    static func words(in text: String) -> [(plain: String, range: Range<String.Index>)] {
        text.split { !$0.isLetter && !$0.isNumber }.map { (plain($0), $0.startIndex..<$0.endIndex) }
    }

    /// One slip in a word of five letters or more, two in a word of nine or more. Two letters swapped are one slip.
    static func isNearly(_ one: String, _ two: String) -> Bool {
        if one == two { return true }
        let one = Array(one), two = Array(two), shorter = min(one.count, two.count)
        let slips = shorter >= 9 ? 2 : shorter >= 5 ? 1 : 0
        guard slips > 0, abs(one.count - two.count) <= slips else { return false }
        var rows = [Array(0...two.count)]
        for i in one.indices {
            var row = [i + 1]
            for j in two.indices {
                var cost = min(row[j] + 1, rows[i][j + 1] + 1, rows[i][j] + (one[i] == two[j] ? 0 : 1))
                if i > 0, j > 0, one[i] == two[j - 1], one[i - 1] == two[j] { cost = min(cost, rows[i - 1][j - 1] + 1) }
                row.append(cost)
            }
            rows.append(row)
        }
        return rows[one.count][two.count] <= slips
    }

    /// Whether two titles share a word that starts with a capital in both. "Old Tom" and "Tom Reed" do.
    static func shareAName(_ one: String, _ two: String) -> Bool {
        if plain(one) == plain(two) { return true }
        func names(_ text: String) -> Set<String> {
            Set(words(in: text).filter { text[$0.range].first!.isUppercase && $0.plain.count > 2 }.map(\.plain))
        }
        return !names(one).isDisjoint(with: names(two))
    }

    // MARK: Cutting

    private static let enders: Set<Character> = [".", "!", "?", "…", "\n", ";", ":", "。", "！", "？"]
    private static let pauses: Set<Character> = [",", "–", "—", ")", "、"]
    /// Dictated text may have no marks at all. Then a new piece begins at a word like these if there is one near.
    private static let joints: Set<String> = [
        "and", "but", "so", "then", "because", "when", "or", "oh", "wait", "no", "who", "which", "actually",
        "et", "mais", "puis", "alors", "quand", "parce", "qui",
        "und", "aber", "dann", "weil", "y", "pero", "entonces", "cuando", "e", "ma", "poi", "quando",
    ]
    private static let shortest = 3, longest = 18

    private static func cut(_ text: String, _ words: [(plain: String, range: Range<String.Index>)]) -> [Range<String.Index>] {
        guard !text.isEmpty else { return [] }
        var starts = [text.startIndex], count = 1, joint: Int?, begun = 0
        for index in words.indices.dropFirst() {
            let between = text[words[index - 1].range.upperBound..<words[index].range.lowerBound]
            // "Mr. Hale" and "J. Hale" are not two sentences.
            let last = words[index - 1], isShort = last.plain.count <= 3 && text[last.range].first!.isUppercase && between == ". "
            let ends = between.contains { enders.contains($0) } && between.contains(where: \.isWhitespace) && !isShort
            let pauses = between.contains { pauses.contains($0) } || between.contains(" - ")
            if (ends && count >= 2) || (pauses && count >= shortest) {
                begin(index)
            } else if count >= longest {
                begin(joint ?? index)
                count = index - begun
            } else if joints.contains(words[index].plain), index - begun >= 5 {
                joint = index
            }
            count += 1
        }
        func begin(_ index: Int) {
            starts.append(words[index].range.lowerBound)
            begun = index
            count = 0
            joint = nil
        }
        return zip(starts, starts.dropFirst() + [text.endIndex]).map { $0..<$1 }
    }
}
