import Foundation

extension StoryRecord {
    /// How the names in the book are spelled, word by word, for a spelling checker that doesn't know them. With "Ilse Brandt"
    /// come "Ilse", "Brandt" and "Brandt's".
    ///
    /// Only names that are sure. The author's word is enough, and so is a name that stands there more than once. One that is
    /// there a single time may be a slip of the hand, but then it looks like another name of the book: "Tobbin" beside "Tobin".
    public var spellings: Set<String> {
        var sure: Set<String> = [], once: Set<String> = []
        for entity in entities where entity.isNamed && entity.kind != .unknown && entity.kindJudgement.certainty >= .likely {
            for name in entity.names {
                let isAuthors = name.judgement.certainty == .certain || entity.kindJudgement.certainty == .certain && name.text == entity.label
                guard isAuthors || name.judgement.certainty == .likely else { continue }
                let words = name.text.split(whereSeparator: \.isWhitespace).map(String.init)
                if isAuthors || entity.isWrittenTwice(name.text) { sure.formUnion(words) } else { once.formUnion(words) }
            }
        }
        // Also against those nobody is sure of, or a slip of a name that is itself there once would go unseen.
        let all = (sure.union(once).union(entities.filter(\.isNamed).flatMap { $0.names.flatMap { $0.text.split(whereSeparator: \.isWhitespace).map(String.init) } }))
            .map { (word: $0, letters: Array($0.lowercased())) }
        let good = once.filter { word in
            let letters = Array(word.lowercased())
            return !all.contains { LanguageRules.maySlip(letters, $0.letters) }
        }
        var result: Set<String> = []
        for word in sure.union(good) {
            // A checker may take "Anne-Marie" for one word or for two.
            for part in [word] + word.split(whereSeparator: { "-\u{2010}\u{2011}".contains($0) }).map(String.init) { result.formUnion(LanguageRules.forms(of: part)) }
        }
        return result
    }
}

extension LanguageRules {
    /// Whether one could be the other with a slip of the hand: a letter wrong, missing or too many, or two that changed places.
    /// Short names differ by a letter and are both right: "Ann", "Ana".
    static func maySlip(_ a: [Character], _ b: [Character]) -> Bool {
        let shorter = min(a.count, b.count), most = max(1, shorter / 4)
        guard a != b, shorter >= 4, abs(a.count - b.count) <= most else { return false }
        if a.count == b.count {
            let other = a.indices.filter { a[$0] != b[$0] }
            if other.count == 2, other[1] == other[0] + 1, a[other[0]] == b[other[1]], a[other[1]] == b[other[0]] { return true }
        }
        return distance(a, b) <= most
    }
}

extension StoryEntity {
    fileprivate func isWrittenTwice(_ name: String) -> Bool { mentions.lazy.filter { $0.passage.quote.string == name }.prefix(2).count == 2 }
}
