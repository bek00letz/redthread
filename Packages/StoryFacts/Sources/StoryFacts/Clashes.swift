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

    /// Her brother here, and her cousin there. Both are shown, and the author is asked which is right.
    func ties(_ ties: [Tie], besides answers: [FactAnswer]) -> [Pair] {
        let shown = ties.filter { $0.basis == .words }
        return shown.indices.flatMap { index in
            shown[..<index].filter { $0.contradicts(shown[index]) }.compactMap { other in
                func fact(_ tie: Tie, of who: ItemID) -> Fact? {
                    facts.first { fact in fact.owner == .item(who) && fact.kin.map { [$0.who, $0.whose] as Set == tie.both } ?? false && tie.quotes.contains(fact.words) }
                }
                // On the card of whichever of the two has both sentences.
                guard let who = [other.one, other.two].first(where: { fact(other, of: $0) != nil && fact(shown[index], of: $0) != nil }),
                      let one = fact(other, of: who), let two = fact(shown[index], of: who), !isFine(one, two, answers) else { return nil }
                return Pair(first: one, second: two)
            }
        }
    }

    /// Whether the author said that both are right.
    private func isFine(_ one: Fact, _ two: Fact, _ answers: [FactAnswer]) -> Bool {
        func isMeant(_ words: Passage, _ conclusion: Conclusion?, _ fact: Fact) -> Bool { conclusion == fact.conclusion && words.isMeant(by: fact.words) }
        return answers.contains { answer in
            guard case .bothRight(let first, let second, let concluded, let other) = answer else { return false }
            return isMeant(first, concluded, one) && isMeant(second, other, two) || isMeant(second, other, one) && isMeant(first, concluded, two)
        }
    }

    /// - Parameter named: those that somebody else who read the book holds against each other.
    func pairs(besides answers: [FactAnswer], and named: [ReadFacts.Two] = []) -> [Pair] {
        func isFine(_ one: Fact, _ two: Fact) -> Bool { self.isFine(one, two, answers) }
        let pages = Dictionary(finders.map { ($0.page.block, $0.page) }, uniquingKeysWith: { first, _ in first })
        var result: [Pair] = []
        // Only what the story itself tells as so, about somebody certain, and not as already past.
        let plain = Dictionary(grouping: facts.filter { $0.owner != nil && $0.saying == .told && !$0.isEarlier && $0.judgement.certainty >= .likely }) { $0.owner! }
        for (owner, facts) in plain {
            for (language, contrast) in languages.flatMap({ language in language.contrasts.map { (language, $0) } }) {
                let values = facts.compactMap { fact in
                    pages[fact.words.block].flatMap { $0.language.code == language.code ? Self.saying(fact, $0) : nil }.flatMap { value(of: fact, on: $0, contrast) }
                }
                guard values.count > 1, !isChanged(contrast, of: owner) else { continue }
                for (index, one) in values.enumerated() {
                    guard let other = values[..<index].first(where: { $0.families.isDisjoint(with: one.families) && $0.beside == one.beside && isOneThing($0.fact, one.fact) }),
                          !result.contains(where: { $0.first.id == other.fact.id || $0.second.id == one.fact.id }) else { continue }
                    if !isFine(other.fact, one.fact) { result.append(Pair(first: other.fact, second: one.fact)) }
                }
            }
        }
        // The same two conclusions are one question, however many sentences lead to them.
        var asked = Set(result.map { [Claim($0.first), Claim($0.second)] as Set })
        for two in named {
            func fact(_ one: ReadFacts.One) -> Fact? {
                plain[.item(one.about)]?.first { fact in
                    fact.words.block == one.words.block && fact.words.range.overlaps(one.words.range)
                        && (fact.conclusion == one.conclusion || fact.conclusion == nil && one.conclusion == Conclusion(one.words.quote.string))
                }
            }
            guard two.first.about == two.second.about, let one = fact(two.first), let other = fact(two.second), one.id != other.id,
                  asked.insert([Claim(one), Claim(other)]).inserted, !isFine(one, other) else { continue }
            result.append(isBefore(one, other) ? Pair(first: one, second: other) : Pair(first: other, second: one))
        }
        let order = Dictionary(facts.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        return result.sorted { (order[$0.second.id] ?? 0) < (order[$1.second.id] ?? 0) }
    }

    /// What a fact says about somebody: its conclusion, or its own words where they stand.
    private struct Claim: Hashable {
        var owner: Who?, conclusion: Conclusion?, id: Fact.ID?
        init(_ fact: Fact) { (owner, conclusion, id) = (fact.owner, fact.conclusion, fact.conclusion == nil ? fact.id : nil) }
    }

    private func isBefore(_ one: Fact, _ two: Fact) -> Bool {
        func place(_ fact: Fact) -> (Int, Int) { (finders.firstIndex { $0.page.block == fact.words.block } ?? .max, fact.words.range.lowerBound) }
        return place(one) < place(two)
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

    /// Where it stands what a fact says: on its page, and for a conclusion on a small one of its own. The words that it rests
    /// on say it in some other way.
    private static func saying(_ fact: Fact, _ page: Page) -> Page? {
        guard let conclusion = fact.conclusion else { return page }
        let block = TextBlock(id: page.block, text: ExactString(conclusion.text))
        let source = Page.Source(block: block, tag: page.source.tag, isAside: false, names: [], sceneInSection: 0)
        return Page(source, section: page.section, world: page.world, scene: page.scene, language: page.language, time: TimeReader())
    }

    /// The value a fact gives, such as "green" for the eyes. Nil when it says nothing of the kind, or two things at once.
    private func value(of fact: Fact, on page: Page, _ contrast: FactLanguage.Contrast) -> Value? {
        let words = page.tokens.indices.filter { fact.conclusion != nil || page.tokens[$0].range.overlaps(fact.words.range) }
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
