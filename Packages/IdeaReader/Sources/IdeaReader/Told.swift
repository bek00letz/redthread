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

    /// One slip in a word of five letters or more, two in a word of nine or more.
    static func isNearly(_ one: String, _ two: String) -> Bool {
        if one == two { return true }
        let one = Array(one), two = Array(two), shorter = min(one.count, two.count)
        let slips = shorter >= 9 ? 2 : shorter >= 5 ? 1 : 0
        guard slips > 0, abs(one.count - two.count) <= slips else { return false }
        var row = Array(0...two.count)
        for i in one.indices {
            var corner = row[0]
            row[0] = i + 1
            for j in two.indices {
                let next = min(row[j] + 1, row[j + 1] + 1, corner + (one[i] == two[j] ? 0 : 1))
                corner = row[j + 1]
                row[j + 1] = next
            }
        }
        return row[two.count] <= slips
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
    private static let shortest = 3, longest = 14

    private static func cut(_ text: String, _ words: [(plain: String, range: Range<String.Index>)]) -> [Range<String.Index>] {
        guard let first = words.first else { return text.isEmpty ? [] : [text.startIndex..<text.endIndex] }
        var starts = [text.startIndex], count = 1, joint: Int?, begun = 0
        _ = first
        for index in words.indices.dropFirst() {
            let between = text[words[index - 1].range.upperBound..<words[index].range.lowerBound]
            let ends = between.contains { enders.contains($0) } && between.contains(where: \.isWhitespace)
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
