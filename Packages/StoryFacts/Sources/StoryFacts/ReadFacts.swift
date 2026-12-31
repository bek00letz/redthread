import ProjectModel
import StoryMemory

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
    /// Those that hold: the words are in the book, on a page that can be read, and told or said there as so.
    /// In reading order, each once, without what the rules found themselves.
    func checked(_ read: ReadFacts, besides found: [Fact], _ finders: [Finder], _ record: StoryRecord) -> [Fact] {
        let all = read.facts + read.pairs.flatMap { [$0.first, $0.second] }
        guard !all.isEmpty else { return [] }
        let order = Dictionary(finders.enumerated().map { ($1.page.block, $0) }, uniquingKeysWith: { first, _ in first })
        let holding = all.compactMap { one -> (page: Int, fact: Fact)? in
            guard let number = order[one.words.block], let entity = record.entity(one.about), case .known(let kind) = entity.kind,
                  kinds.contains(where: { $0.kind == one.kind && $0.about == kind }) else { return nil }
            let finder = finders[number], page = finder.page
            guard page.world == entity.world, let range = page.find(one.words), let index = page.tokens.firstIndex(where: { $0.range.overlaps(range) }),
                  let saying = finder.saying(at: index) else { return nil }
            let words = page.passage(range)
            // What only repeats the words concludes nothing.
            let conclusion = one.conclusion == Conclusion(words.quote.string) ? nil : one.conclusion
            return (number, Fact(
                id: .init(block: page.block, words: words.quote, number: 0, owner: .item(entity.id), conclusion: conclusion), section: page.section,
                world: page.world, owner: .item(entity.id), candidates: [], kind: one.kind, words: words, sentence: page.sentence(of: index), saying: saying,
                isEarlier: one.isEarlier, judgement: Judgement(.likely, [.modelSuggests]), alsoAt: []
            ))
        }
        return holding.sorted { ($0.page, $0.fact.words.range.lowerBound) < ($1.page, $1.fact.words.range.lowerBound) }.reduce(into: []) { kept, one in
            let fact = one.fact
            func isKnown(_ other: Fact) -> Bool {
                other.owner == fact.owner && other.conclusion == fact.conclusion && other.words.block == fact.words.block && other.words.range.overlaps(fact.words.range)
            }
            if !found.contains(where: isKnown), !kept.contains(where: isKnown) { kept.append(fact) }
        }
    }
}
