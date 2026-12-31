import ProjectModel
import StoryMemory
import StoryTime

/// Finds two facts that can't both be true at once. It would rather miss one than ask for nothing, because the author
/// stops looking after a few false alarms.
struct Clashes {
    let facts: [Fact]
    let finders: [Finder]

    private struct Value {
        var fact: Fact
        var families: Set<String>
        /// What else must be the same: a scar on a cheek and one on an arm are two scars.
        var beside: Set<String>
    }

    func pairs(besides answers: [FactAnswer]) -> [Pair] {
        let fine = answers.compactMap { answer in if case .bothRight(let one, let two) = answer { (one, two) } else { nil } }
        let pages = Dictionary(finders.map { ($0.page.block, $0.page) }, uniquingKeysWith: { first, _ in first })
        var result: [Pair] = []
        // Only what the story itself tells as so, about somebody certain, and not as already past.
        let plain = Dictionary(grouping: facts.filter { $0.owner != nil && $0.saying == .told && !$0.isEarlier && $0.judgement.certainty >= .likely }) { $0.owner! }
        for (owner, facts) in plain {
            for (language, contrast) in languages.flatMap({ language in language.contrasts.map { (language, $0) } }) {
                let values = facts.compactMap { fact in
                    pages[fact.words.block].flatMap { $0.language.code == language.code ? value(of: fact, on: $0, contrast) : nil }
                }
                guard values.count > 1, !isChanged(contrast, of: owner) else { continue }
                for (index, one) in values.enumerated() {
                    guard let other = values[..<index].first(where: { $0.families.isDisjoint(with: one.families) && $0.beside == one.beside && isOneThing($0.fact, one.fact) }),
                          !result.contains(where: { $0.first.id == other.fact.id || $0.second.id == one.fact.id }) else { continue }
                    let isFine = fine.contains { pair in
                        pair.0.isMeant(by: other.fact.words) && pair.1.isMeant(by: one.fact.words)
                            || pair.1.isMeant(by: other.fact.words) && pair.0.isMeant(by: one.fact.words)
                    }
                    if !isFine { result.append(Pair(first: other.fact, second: one.fact)) }
                }
            }
        }
        let order = Dictionary(facts.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        return result.sorted { (order[$0.second.id] ?? 0) < (order[$1.second.id] ?? 0) }
    }

    /// Red hair the author put under what somebody carries is no hair of theirs. What was only sorted says less.
    private func isOneThing(_ one: Fact, _ two: Fact) -> Bool {
        one.kind == two.kind || one.judgement.certainty != .certain && two.judgement.certainty != .certain
    }

    private var languages: [FactLanguage] {
        finders.reduce(into: []) { result, finder in
            let language = finder.page.language
            if !result.contains(where: { $0.code == language.code }) { result.append(language) }
        }
    }

    /// The value a fact gives, such as "green" for the eyes. Nil when it says nothing of the kind, or two things at once.
    private func value(of fact: Fact, on page: Page, _ contrast: FactLanguage.Contrast) -> Value? {
        let words = page.tokens.indices.filter { page.tokens[$0].range.overlaps(fact.words.range) }
        func part(_ index: Int) -> String? { page.value("bodyPart", index) ?? page.value("mark", index).map { _ in page.tokens[index].key } }
        guard let thing = words.first(where: { part($0).map(contrast.things.contains) ?? false }),
              // "One green eye" leaves room for another.
              !words.contains(where: { page.has("one", $0) }), !page.stretch(of: thing).contains(where: { contrast.changedBy.contains(page.tokens[$0].key) })
        else { return nil }
        // "Black with anger", "green eyes in the lamplight": so only then, or only there.
        guard !contrast.beside.isEmpty || !words.contains(where: { page.has("preposition", $0) }) else { return nil }
        let beside = Set(words.compactMap(part)).intersection(contrast.beside).subtracting(contrast.things)
        guard contrast.beside.isEmpty == beside.isEmpty else { return nil }
        let families = words.compactMap { contrast.values[page.tokens[$0].key] }
        // "Black and white hair" has two values and is left alone.
        guard let first = families.first, families.allSatisfy({ !$0.isDisjoint(with: first) }), first.isDisjoint(with: contrast.comesWithTime) else { return nil }
        return Value(fact: fact, families: families.reduce(into: []) { $0.formUnion($1) }, beside: beside)
    }

    /// Whether the book says anywhere near this person that the thing was changed: "her hair had turned", "she wore a wig".
    private func isChanged(_ contrast: FactLanguage.Contrast, of owner: Who) -> Bool {
        finders.contains { finder in
            let page = finder.page
            if page.tokens.contains(where: { contrast.alwaysChangedBy.contains($0.key) }), page.tokens.indices.contains(where: { finder.mayMean(owner, at: $0) != nil }) {
                return true
            }
            return page.tokens.indices.contains { index in
                contrast.changedBy.contains(page.tokens[index].key) && page.stretch(of: index).contains { finder.mayMean(owner, at: $0) != nil }
                    && page.stretch(of: index).contains { page.value("bodyPart", $0).map(contrast.things.contains) ?? false || page.has("mark", $0) }
            }
        }
    }
}

extension Passage {
    /// Whether an answer about the other passage is about these words.
    func isMeant(by other: Passage) -> Bool {
        let words = quote.string, said = other.quote.string
        return block == other.block && range.overlaps(other.range) && (words.contains(said) || said.contains(words))
    }
}
