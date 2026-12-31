import ProjectModel
import StoryMemory
import StoryTime

/// A passage that speaks of a fact, for when the author changes it: "her eyes are grey now, where did I say green?"
public struct Echo: Hashable, Sendable {
    /// The whole sentence.
    public var sentence: Passage
    /// The words in it that speak of the same thing.
    public var words: [Passage]
    /// False when the sentence may be about somebody else.
    public var isSure: Bool
}

extension FactReading {
    /// Every sentence that speaks of the same thing about the same person or place, in reading order, however it is said:
    /// also in speech, in a dream or as a comparison. A list to look at. Nothing is rewritten and no words are offered.
    public func echoes(of fact: Fact) -> [Echo] {
        guard let owner = fact.owner, let home = pages.first(where: { $0.block == fact.words.block }) else { return [] }
        let words = home.tokens.indices.filter { home.tokens[$0].range.overlaps(fact.words.range) }
        /// What a word is about: "eye" for "eyes" and "eyed". Otherwise the word itself.
        func meaning(_ page: Page, _ index: Int) -> String {
            page.value("bodyPart", index) ?? page.value("kin", index) ?? page.tokens[index].key
        }
        // The thing is enough if there is one. Otherwise at least half of the words that carry meaning.
        let things = Set(words.filter { index in ["bodyPart", "mark", "kin", "job", "clothes"].contains { home.has($0, index) } }.map { meaning(home, $0) })
        let others = Set(words.filter { index in
            home.tokens[index].name != nil || !["article", "preposition", "boundary", "be", "have", "adverb", "possessive", "subject", "and", "number", "often"].contains { home.has($0, index) }
        }.map { meaning(home, $0) })
        let wanted = things.isEmpty ? others : things, enough = things.isEmpty ? (others.count + 1) / 2 : 1
        guard !wanted.isEmpty else { return [] }

        var result: [Echo] = []
        for finder in finders {
            let page = finder.page
            guard page.world == fact.world else { continue }
            for sentence in Dictionary(grouping: page.tokens.indices, by: { page.stretches[page.tokens[$0].stretch].sentence }).sorted(by: { $0.key < $1.key }).map(\.value) {
                let hits = sentence.filter { wanted.contains(meaning(page, $0)) }
                guard Set(hits.map { meaning(page, $0) }).count >= enough else { continue }
                let isSame = hits.contains { page.tokens[$0].range.overlaps(fact.words.range) } && page.block == fact.words.block
                let meant = sentence.compactMap { finder.mayMean(owner, at: $0) }
                guard isSame || !meant.isEmpty else { continue }
                result.append(Echo(
                    sentence: page.sentence(of: sentence[0]), words: hits.map { page.passage(words: $0...$0) }, isSure: isSame || meant.contains(true)
                ))
            }
        }
        return result
    }
}

extension Finder {
    /// Whether a word means somebody: true if it does, false if it may, nil if it doesn't.
    func mayMean(_ who: Who, at index: Int) -> Bool? {
        let page = pages[number]
        let owner: Owner?
        if let name = page.tokens[index].name {
            owner = name.isSure ? .one(.item(name.item)) : .open([.item(name.item)])
        } else if let group = page.value("subject", index) ?? page.value("possessive", index) ?? page.value("object", index) {
            // "You have your father's eyes": whoever is spoken to in this scene.
            if group == "you" {
                let near = pages.indices.filter { abs($0 - number) < 3 && pages[$0].scene == page.scene }
                return near.contains { pages[$0].tokens.contains { $0.name.map { .item($0.item) == who } ?? false } } ? false : nil
            }
            owner = pronoun(group, index)
        } else {
            return nil
        }
        switch owner {
        case .one(who): return true
        case .open(let list) where list.contains(who): return false
        default: return nil
        }
    }
}
