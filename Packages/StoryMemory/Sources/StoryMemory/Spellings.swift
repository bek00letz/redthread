import Foundation

extension StoryRecord {
    /// How the names in the book are spelled, word by word, for a spelling checker that doesn't know them. With "Ilse Brandt"
    /// come "Ilse", "Brandt" and "Brandt's".
    ///
    /// Only names that are sure. The author's word is enough. Otherwise it has to stand there more than once, because a name
    /// that is there a single time may be a slip of the hand.
    public var spellings: Set<String> {
        var result: Set<String> = []
        for entity in entities where entity.isNamed && entity.kind != .unknown && entity.kindJudgement.certainty >= .likely {
            for name in entity.names {
                let isAuthors = name.judgement.certainty == .certain || entity.kindJudgement.certainty == .certain && name.text == entity.label
                guard isAuthors || name.judgement.certainty == .likely && entity.isWrittenTwice(name.text) else { continue }
                for word in name.text.split(whereSeparator: \.isWhitespace).map(String.init) {
                    // A checker may take "Anne-Marie" for one word or for two.
                    for part in [word] + word.split(whereSeparator: { "-\u{2010}\u{2011}".contains($0) }).map(String.init) { result.formUnion(LanguageRules.forms(of: part)) }
                }
            }
        }
        return result
    }
}

extension StoryEntity {
    fileprivate func isWrittenTwice(_ name: String) -> Bool { mentions.lazy.filter { $0.passage.quote.string == name }.prefix(2).count == 2 }
}
