import ProjectModel
import StoryMemory
import StoryTime

/// Whose something is: one, or an open question about several.
enum Owner: Hashable, Sendable {
    case one(Who)
    case open([Who])

    var candidates: [Who] { switch self { case .one(let who): [who]; case .open(let list): list } }
}

/// Works out whom "he" and "she" mean. It only answers when there is nobody else it could be. Otherwise it is a question.
struct People: Hashable, Sendable {
    /// The pronoun each person goes by, where a title says it, or the book shows it again and again.
    private(set) var pronouns: [ItemID: String] = [:]
    /// Without those of whom nobody knows whether they are somebody or somewhere. Nothing is said of them.
    private(set) var kinds: [ItemID: EntityKind] = [:]

    init(_ pages: [Page]) {
        var votes: [ItemID: [String: Int]] = [:], titles: [ItemID: String] = [:]
        for page in pages {
            for token in page.tokens {
                guard let name = token.name else { continue }
                if case .known(let kind) = name.kind { kinds[name.item] = kind }
                // "Uncle Tobin", and not somebody whose name is King.
                if name.isSure, page.text.words(at: token.range).contains(where: \.isWhitespace), let title = LanguageRules.pronoun(ofTitle: token.key) { titles[name.item] = title }
            }
            // A letter names whom it is written to, and its "he" is somebody else.
            guard page.kind != .letter else { continue }
            // "Runa put down her cup": one sentence that is about one person, with a pronoun after the name.
            for sentence in Dictionary(grouping: page.tokens.indices, by: { page.tokens[$0].stretch }).values where !page.stretches[page.tokens[sentence[0]].stretch].isQuoted {
                let people = Set(sentence.compactMap { page.tokens[$0].person?.item })
                guard people.count == 1, let first = sentence.first(where: { page.tokens[$0].person != nil }), page.tokens[first].person!.isSure,
                      !sentence.contains(where: { Self.isStranger(page, $0) }) else { continue }
                let groups = Set(sentence.filter { $0 > first }.compactMap { page.value("possessive", $0) ?? page.value("object", $0) }.filter { ["he", "she"].contains($0) })
                if groups.count == 1 { votes[people.first!, default: [:]][groups.first!, default: 0] += 1 }
            }
        }
        pronouns = votes.compactMapValues { votes in
            let most = votes.max { $0.value < $1.value }!
            return most.value > 1 && votes.allSatisfy { $0.key == most.key || $0.value * 4 <= most.value } ? most.key : nil
        }.merging(titles) { _, title in title }
    }

    /// Whether somebody may go by a pronoun, as far as the book has shown.
    func may(_ owner: Owner, be group: String) -> Bool {
        owner.candidates.allSatisfy { who in if case .item(let item) = who { pronouns[item].map { $0 == group } ?? true } else { false } }
    }

    /// Whether a word may be somebody the memory doesn't know: "the man", or a name it hasn't found.
    /// In "he was a tall man" the man is still he.
    static func isStranger(_ page: Page, _ index: Int) -> Bool {
        let token = page.tokens[index]
        if let person = token.person { return !person.isSure }
        if let name = token.name {
            // "He" may be this one, and nobody knows whether it is anyone.
            return switch name.kind { case .unknown: true; case .known: false }
        }
        if page.has("someone", index) {
            var before = index - 1
            while before >= 0, index - before < 6, !page.has("be", before), page.tokens[before].name == nil,
                  !["and", "possessive", "boundary", "preposition"].contains(where: { page.has($0, before) }) { before -= 1 }
            return !page.has("be", max(before, 0))
        }
        let isFirst = index == page.stretch(of: index).lowerBound
        return token.isCapitalised && !isFirst && !page.has("calendar", index) && !page.has("subject", index)
    }

    /// Whom a pronoun of a group means at a word outside quotation marks.
    func who(_ group: String, at index: Int, of pages: [Page], page number: Int) -> Owner? {
        let page = pages[number]
        let isQuoted = page.stretches[page.tokens[index].stretch].isQuoted
        func fits(_ item: ItemID) -> Bool { pronouns[item].map { $0 == group } ?? true }
        /// Everybody named before a word, the nearest first, and whether there is somebody unknown among them.
        func before(_ page: Page, _ end: Int, withSpeech: Bool = false) -> (people: [Who], isOpen: Bool) {
            var people: [Who] = [], isOpen = false, isPassing: Set<ItemID> = []
            for index in page.tokens.indices.prefix(end).reversed()
            where withSpeech || page.stretches[page.tokens[index].stretch].isQuoted == isQuoted {
                if let person = page.tokens[index].person, fits(person.item) {
                    // "In the absence of Jane, he …" is about somebody else, unless Jane is known to be a "he".
                    let isAside = index > 0 && page.has("preposition", index - 1) && pronouns[person.item] == nil
                    if people.contains(.item(person.item)) {
                        if !isAside { isPassing.remove(person.item) }
                    } else {
                        people.append(.item(person.item))
                        if isAside { isPassing.insert(person.item) }
                    }
                    if !person.isSure { isOpen = true }
                } else if Self.isStranger(page, index), page.value("someone", index).map({ $0.isEmpty || $0 == group }) ?? true {
                    isOpen = true
                }
            }
            return (people, isOpen || !isPassing.isEmpty)
        }
        let here = before(page, index)
        // In speech and letters the only one named may be the one spoken to: "Dear Mara, he has a wife."
        let mayBeAddressed = isQuoted || page.kind == .letter
        func isKnown(_ who: Who) -> Bool { if case .item(let item) = who { pronouns[item] == group } else { false } }
        if !here.people.isEmpty {
            let isSure = here.people.count == 1 && !here.isOpen && (!mayBeAddressed || isKnown(here.people[0]))
            return isSure ? .one(here.people[0]) : .open(here.people)
        }
        // Nobody so far in this paragraph. Look back in the scene, and be sure only if there was nobody else in it.
        guard !isQuoted else { return nil }
        var nearest: [Who] = [], all: Set<Who> = [], isOpen = here.isOpen
        for earlier in pages[..<number].reversed() {
            guard earlier.section == page.section, earlier.scene == page.scene else { break }
            let found = before(earlier, earlier.tokens.count, withSpeech: true)
            if nearest.isEmpty { nearest = found.people }
            all.formUnion(found.people)
            isOpen = isOpen || found.isOpen
        }
        guard let first = nearest.first else { return nil }
        return all.count == 1 && !isOpen ? .one(first) : .open(nearest)
    }
}
