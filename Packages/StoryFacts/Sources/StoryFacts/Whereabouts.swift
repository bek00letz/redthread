import ProjectModel
import StoryTime

extension FactReading {
    /// Whether the book spends time in a place: somebody is there, comes there or leaves it, and the story itself tells so.
    /// What people say, dream or remember doesn't count, and neither does where somebody lives. It rather misses a place than
    /// takes one that is only named.
    public func isSomebodyThere(_ place: ItemID) -> Bool { finders.contains { finder in finder.whereabouts().contains { $0.place == place } } }
}

extension Finder {
    /// Every place somebody is in, comes to or leaves here.
    func whereabouts() -> [Whereabout] {
        page.tokens.indices.compactMap { index in
            guard let name = page.tokens[index].place, name.isSure else { return nil }
            // "INT. LARKHOUSE - NIGHT"
            if page.kind == .sceneHeading { return Whereabout(place: name.item, who: nil, words: page.sentence(of: index)) }
            guard page.stretches[page.tokens[index].stretch].telling != .remembered, saying(at: index) == .told, let somebody = somebodyThere(index) else { return nil }
            return Whereabout(place: name.item, who: who(somebody), words: page.sentence(of: index))
        }
    }

    /// Nobody, where it may be one of several or there is more than one: "Ilse and Tobin", "they".
    private func who(_ index: Int) -> Who? {
        if let person = page.tokens[index].person { return isOneOfSeveral(index) ? nil : .item(person.item) }
        if let group = page.value("subject", index), case .one(let who)? = pronoun(group, index) { return who }
        return nil
    }

    /// "Ilse waited in Larkhouse", "she reached the old mill" and "they went back to Vell".
    /// - Returns: where the words for that somebody stand.
    private func somebodyThere(_ index: Int) -> Int? {
        let start = page.stretch(of: index).lowerBound
        var word = index - 1
        while word > start, ["article", "beforeName", "describing"].contains(where: { page.has($0, word) }) { word -= 1 }
        guard word > start, page.has("atPlace", word) || page.has("reach", word) || page.has("to", word) else { return nil }
        let somebody = (start..<word).last { at in
            if let person = page.tokens[at].person { return person.isSure && !page.tokens[at].isPossessive && !(at > start && page.has("preposition", at - 1)) }
            return page.value("subject", at).map { !["it", "you", "who"].contains($0) } ?? false
        }
        guard let somebody else { return nil }
        let between = (somebody + 1)..<word
        // "To" alone is also where a letter goes.
        if page.has("to", word), !between.contains(where: { page.has("go", $0) }) { return nil }
        let isElsewhere = between.contains { at in
            // "She had an aunt in Vell", "he was a baker in Vell", "she slept while the war in Vell went on".
            page.has("elsewhere", at) || page.has("not", at) || page.has("have", at) || page.has("to", at) || page.has("boundary", at) && !page.has("and", at)
                || page.has("be", at) && page.has("article", at + 1)
        }
        return isElsewhere ? nil : somebody
    }
}
