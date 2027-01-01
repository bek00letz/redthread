import ProjectModel
import StoryMemory
import StoryTime

/// What somebody else who read the book says about it, for example a language model that reads whole chapters.
/// None of it is taken on trust: `FactReader` looks up every word in the book, and asks how and by whom it is said there.
public struct ReadFacts: Hashable, Sendable {
    public struct One: Hashable, Sendable {
        /// A person or place of the record.
        public var about: ItemID
        public var kind: FactKind
        /// The words of the book that it rests on. Without them it is nothing.
        public var words: Passage
        /// Nil if the words say it themselves.
        public var conclusion: Conclusion?
        /// It was so before, and is told as past.
        public var isEarlier: Bool

        public init(about: ItemID, _ kind: FactKind, _ words: Passage, _ conclusion: Conclusion? = nil, isEarlier: Bool = false) {
            self.about = about
            self.kind = kind
            self.words = words
            self.conclusion = conclusion
            self.isEarlier = isEarlier
        }
    }

    /// Two about the same person or place that can't both be true at once.
    public struct Two: Hashable, Sendable {
        public var first: One
        public var second: One

        public init(_ first: One, _ second: One) {
            self.first = first
            self.second = second
        }
    }

    public var facts: [One]
    /// Their halves need not be among the facts.
    public var pairs: [Two]

    public init(_ facts: [One] = [], pairs: [Two] = []) {
        self.facts = facts
        self.pairs = pairs
    }
}

/// Whoever reads the book besides the rules.
public protocol FactSource: Sendable {
    /// What is known about this state of the book already. It is asked at every reading, so it must not wait for anything.
    func facts(in project: Project, about record: StoryRecord) -> ReadFacts
}

extension FactReader {
    /// Adds those that hold: the words are in the book, on a page that can be read, and told or said there as so. In reading order,
    /// each once.
    ///
    /// What the rules found too is one fact and stays as it is. Where they couldn't tell whose it is, this says it. Where they are
    /// sure that it is somebody else's, they are right.
    func add(_ read: ReadFacts, to found: inout [Fact], _ answers: [FactAnswer], _ finders: [Finder], _ record: StoryRecord) {
        let all = read.facts + read.pairs.flatMap { [$0.first, $0.second] }
        guard !all.isEmpty else { return }
        let order = Dictionary(finders.enumerated().map { ($1.page.block, $0) }, uniquingKeysWith: { first, _ in first })
        let holding = all.compactMap { one in order[one.words.block].flatMap { number in fact(one, finders[number], record).map { (page: number, fact: $0) } } }
            .sorted { ($0.page, $0.fact.words.range.lowerBound) < ($1.page, $1.fact.words.range.lowerBound) }.map(\.fact)
        var byBlock = Dictionary(grouping: found.indices, by: { found[$0].words.block })
        for fact in holding {
            let beside = (byBlock[fact.words.block] ?? []).filter { found[$0].conclusion == fact.conclusion && found[$0].words.range.overlaps(fact.words.range) }
            // "A deaf dog" is theirs, also where "lived over the shop with a deaf dog" says where they live. Hardly more or fewer words
            // are the same, whatever kind somebody puts them under.
            func isSame(_ index: Int) -> Bool {
                let range = found[index].words.range
                return fact.conclusion != nil || found[index].kind == fact.kind || range.clamped(to: fact.words.range).count * 2 > max(range.count, fact.words.range.count)
            }
            if beside.contains(where: { found[$0].owner == fact.owner && isSame($0) }) { continue }
            if fact.conclusion == nil, let owner = fact.owner {
                let isDenied = answers.contains { if case .notAbout(let place, let item, nil) = $0 { .item(item) == owner && fact.isDenied(at: place, nil) } else { false } }
                if let index = beside.first(where: { found[$0].kind == fact.kind && found[$0].isOpen(to: owner) }), !isDenied {
                    (found[index].owner, found[index].id.owner, found[index].candidates, found[index].judgement) = (owner, owner, [], fact.judgement)
                    continue
                }
                if beside.contains(where: { if case .item? = found[$0].owner { found[$0].kind == fact.kind } else { false } }) { continue }
            }
            byBlock[fact.words.block, default: []].append(found.count)
            found.append(fact)
        }
    }

    private func fact(_ one: ReadFacts.One, _ finder: Finder, _ record: StoryRecord) -> Fact? {
        let page = finder.page
        guard let entity = record.entity(one.about), case .known(let kind) = entity.kind, kinds.contains(where: { $0.kind == one.kind && $0.about == kind }),
              page.world == entity.world, let range = page.find(one.words), case let tokens = page.tokens.indices.filter({ page.tokens[$0].range.overlaps(range) }),
              let first = tokens.first, let saying = finder.saying(at: first), tokens.allSatisfy({ finder.saying(at: $0) != nil }), !finder.isDenied(first) else { return nil }
        let words = page.passage(range)
        // What only repeats the words concludes nothing.
        let conclusion = one.conclusion == Conclusion(words.quote.string) ? nil : one.conclusion
        return Fact(
            id: .init(block: page.block, words: words.quote, number: 0, owner: .item(entity.id), conclusion: conclusion), section: page.section,
            world: page.world, owner: .item(entity.id), candidates: [], kind: one.kind, words: words, sentence: page.sentence(of: first), saying: saying,
            isEarlier: one.isEarlier || finder.isToldAsPast(first...tokens.last!), judgement: Judgement(.likely, [.modelSuggests]), alsoAt: []
        )
    }
}

extension Fact {
    /// Whether nobody knows yet whose it is, and it may be theirs. "I" may be anybody with a name.
    fileprivate func isOpen(to who: Who) -> Bool {
        switch owner {
        case nil: candidates.contains(who)
        case .narrator: true
        case .item: false
        }
    }
}
