import ProjectModel
import StoryMemory

/// Which cards may be one person, as questions and never as an answer.
///
/// The memory goes by how names are written, so it asks whether "Mr. Marsh" is Ann Marsh, and never whether "Lizzy" is
/// Elizabeth. Here the book itself has a say as well: whom it calls "she", and whom it names side by side as two people.
/// A question whose answer anybody can see is worse than none, so in doubt nothing is asked.
struct WhoIsWho {
    /// What is known about how somebody is called.
    private struct Person {
        var entity: StoryEntity
        var names: [PersonName]
        var pronoun: String?

        var id: ItemID { entity.id }
        /// "Miss Bennet" has none, and of "Lucas" nobody knows.
        var firsts: Set<String> { Set(names.compactMap(\.first)) }
        var families: Set<String> { Set(names.compactMap(\.family)) }
        /// "Mrs. John Vance" says whose wife she is, and not what she is called.
        var husbands: Set<String> { Set(names.compactMap(\.husband)) }
        var bare: Set<String> { Set(names.compactMap(\.only)) }
        var titles: Set<String> { Set(names.flatMap(\.titles)) }
        /// Never without the rank, except by the bare name, and nobody calls Lady Catherine that.
        var hasRank: Bool { let known = names.filter { $0.only == nil }; return !known.isEmpty && known.allSatisfy(\.hasRank) }
        /// "Mrs. Vance" has her family name from her husband.
        var isByMarriage: Bool { titles.contains(where: LanguageRules.titlesWithHisName.contains) }
        var isFull: Bool { names.contains { $0.first != nil && $0.family != nil } }
    }

    private struct Two: Hashable {
        var both: Set<ItemID>
        init(_ one: ItemID, _ two: ItemID) { both = [one, two] }
    }

    private let record: StoryRecord
    private var people: [ItemID: Person] = [:]
    /// Named side by side: "Jane and Elizabeth". Nobody is that with themselves.
    private var sideBySide: Set<Two> = []
    /// The kin somebody has: "father", "mother".
    private var kin: [ItemID: Set<String>] = [:]
    /// The same, where the book doesn't say who that is: "her sister", and the words.
    private var relatives: [ItemID: [(String, Passage)]] = [:]
    /// What the book calls somebody to anybody: Jane is a sister, from "her sister Jane".
    private var called: [ItemID: Set<String>] = [:]
    /// Whom the book says it of by name: "her sister Jane".
    private var named: Set<Two> = []
    /// By the wife, where her name says who it is.
    private var husbands: [ItemID: ItemID] = [:]
    /// In how many sentences both are named.
    private var together: [Two: Int] = [:]

    init(_ record: StoryRecord, _ pages: [Page], _ shown: People?, ties: [Fact]) {
        self.record = record
        let known = shown?.pronouns ?? [:]
        var votes: [ItemID: [String: Int]] = [:]
        for page in pages {
            for sentence in Dictionary(grouping: page.tokens.indices, by: { page.tokens[$0].stretch }).values {
                let named = sentence.filter { page.tokens[$0].person != nil }
                guard let first = named.first else { continue }
                let items = Set(named.map { page.tokens[$0].person!.item })
                if items.count == 1, page.kind != .letter, !page.stretches[page.tokens[first].stretch].isQuoted {
                    let groups = Set(sentence.filter { $0 > first }.compactMap { page.value("possessive", $0) ?? page.value("object", $0) }.filter { ["he", "she"].contains($0) })
                    if groups.count == 1 { votes[items.first!, default: [:]][groups.first!, default: 0] += 1 }
                }
                var seen: Set<Two> = []
                for (index, one) in named.enumerated() {
                    for two in named[(index + 1)...] where page.tokens[one].person!.item != page.tokens[two].person!.item {
                        let pair = Two(page.tokens[one].person!.item, page.tokens[two].person!.item), between = one + 1..<two
                        // "Elizabeth, called Lizzy by all of them"
                        if between.contains(where: { page.has("called", $0) }) { continue }
                        seen.insert(pair)
                        if between.count < 3, between.allSatisfy({ page.has("and", $0) || page.has("preposition", $0) }), !between.isEmpty { sideBySide.insert(pair) }
                    }
                }
                for pair in seen { together[pair, default: 0] += 1 }
            }
        }
        let byBlock = Dictionary(pages.map { ($0.block, $0) }, uniquingKeysWith: { first, _ in first })
        for case (let who?, let word) in ties.map({ ($0.kin?.who, $0.kin?.word ?? "") }) { called[who, default: []].insert(word) }
        for tie in ties {
            guard case .item(let owner)? = tie.owner, let page = byBlock[tie.words.block] else { continue }
            let words = page.tokens.indices.filter { page.tokens[$0].range.overlaps(tie.words.range) }
            for index in words { if let other = page.tokens[index].person?.item, other != owner { named.insert(Two(owner, other)) } }
            for index in words {
                guard let word = page.value("kin", index) else { continue }
                kin[owner, default: []].insert(word)
                // "Her sister Jane" says who, and "her brother-in-law" is something else.
                if index == words.last, !words.contains(where: { page.tokens[$0].person != nil && page.tokens[$0].person!.item != owner }) {
                    relatives[owner, default: []].append((word, tie.words))
                }
            }
            // "Mrs. Vance is my mother," said Marta. Nobody is their own.
            for token in page.tokens where token.range.overlaps(tie.sentence.range) {
                if let other = token.person?.item, other != owner { sideBySide.insert(Two(owner, other)) }
            }
        }
        for entity in record.entities where entity.isNamed && entity.kind != .known(.place) {
            let names = entity.names.compactMap { PersonName($0.text, titleWords: record.titleWords) }
            // Nobody knows yet whether Kitty is somebody. That Kitty is short for Catherine says a lot.
            if entity.kind == .unknown, !names.contains(where: { !LanguageRules.fullNames(behind: $0.only ?? "").isEmpty }) { continue }
            let seen = (votes[entity.id] ?? [:]).max { $0.value < $1.value }.flatMap { most in
                votes[entity.id]!.allSatisfy { $0.key == most.key || $0.value * 4 <= most.value } ? most.key : nil
            }
            // A title says it best, then the book, and only then what the name is known for.
            let pronoun = LanguageRules.pronoun(ofTitles: names.flatMap(\.titles)) ?? known[entity.id] ?? seen ?? names.lazy.compactMap { ($0.first ?? $0.only).flatMap(LanguageRules.pronoun(ofFirstName:)) }.first
            people[entity.id] = Person(entity: entity, names: names, pronoun: pronoun)
        }
        // "Mrs. Tobin Hale", where the book has a Tobin Hale who is he.
        let men = people.values.filter { $0.pronoun == "he" }
        for (id, person) in people where person.titles.contains(where: LanguageRules.wives.contains) {
            people[id]!.names = person.names.map { name in
                guard name.titles.contains(where: LanguageRules.wives.contains), let first = name.first, let family = name.family,
                      men.contains(where: { $0.entity.world == person.entity.world && $0.firsts.contains(first) && $0.families.contains(family) }) else { return name }
                var name = name
                (name.first, name.husband) = (nil, first)
                return name
            }
        }
        for tie in marriages() { husbands[tie.two] = tie.one }
    }

    // MARK: Asking

    /// Everything the memory asks, with what this knows better in place of its own.
    func questions() -> [MemoryQuestion] {
        // Nothing but the way the names are written speaks for these. What a model said or another alphabet shows is something else.
        let judged = record.questions.filter { question in
            let ids: [ItemID] = switch question.subject {
            case .same(let one, let two): [one, two]
            case .which(let one, let options): [one] + options
            case .kind, .shared, .meant, .inside: []
            }
            return !ids.isEmpty && ids.allSatisfy { people[$0] != nil } && question.reasons.allSatisfy([.withTitle, .surname, .severalShareThisName].contains)
        }
        var asked: [(one: ItemID, options: [ItemID], world: WorldID, reasons: [Reason])] = judged.map { question in
            switch question.subject {
            case .same(let one, let two): (one, narrowed(one, [two]), question.world, question.reasons)
            case .which(let one, let options): (one, narrowed(one, options), question.world, question.reasons)
            case .kind(let one), .shared(let one, _), .meant(let one, _), .inside(let one, _): (one, [], question.world, question.reasons)
            }
        }
        // Where there is a Miss Marsh, whoever may be her is hardly Mrs. Marsh as well.
        let unmarried = Set(asked.filter { !people[$0.one]!.titles.isDisjoint(with: LanguageRules.misses) }.flatMap(\.options))
        for index in asked.indices where people[asked[index].one]!.firsts.isEmpty && !people[asked[index].one]!.titles.isDisjoint(with: LanguageRules.wives.union(["lady"])) {
            asked[index].options.removeAll(where: unmarried.contains)
        }
        // What a model said or the names themselves say has been asked already.
        let others = Set(record.questions.compactMap { if case .same(let one, let two) = $0.subject { Two(one, two) } else { nil } })
        for (one, options, world) in shortForms(besides: Set(asked.filter { !$0.options.isEmpty }.map(\.one)), others) { asked.append((one, options, world, [.shortForm])) }
        for (one, two, world) in sameButForCapitals() { asked.append((one, [two], world, [.sameSpelling])) }

        // Two who may be one are one choice, and whether they are is asked by itself.
        var partner: [ItemID: ItemID] = [:]
        for question in asked where question.options.count == 1 { partner[question.one] = question.options[0] }
        func main(_ id: ItemID) -> ItemID {
            var id = id, steps = 0
            while let next = partner[id], steps < partner.count { (id, steps) = (next, steps + 1) }
            return id
        }
        // Whoever may be Catherine is somebody, and if not, it is asked then.
        let somebody = Set(asked.filter { $0.reasons == [.shortForm] }.map(\.one))
        let replaced = Set(judged.map(\.id) + record.questions.filter { if case .kind(let one) = $0.subject { somebody.contains(one) } else { false } }.map(\.id))
        return record.questions.filter { !replaced.contains($0.id) } + asked.compactMap { one, options, world, reasons in
            var options = options.count == 1 ? options : options.map(main).enumerated().reduce(into: []) { kept, next in
                if next.element != one, !kept.contains(next.element), !areTwo(one, next.element) { kept.append(next.element) }
            }
            // Beside somebody the book is full of, a name written once or twice is no guess.
            let most = options.compactMap { people[$0]?.entity.mentions.count }.max() ?? 0
            options.removeAll { people[$0]!.entity.mentions.count * 20 < most }
            // One place where nobody knows whom "John" means can be asked about there.
            let isPassing = reasons.contains(.severalShareThisName) && people[one]!.entity.mentions.count < 2
            guard !isPassing, !options.isEmpty, options.count < 4 else { return nil }
            let evidence = options.count == 1 ? near(one, options[0]) : ([one] + options).compactMap { people[$0]!.entity.mentions.first?.passage }
            return MemoryQuestion(options.count == 1 ? .same(one, options[0]) : .which(one, options), in: world, reasons, evidence: evidence)
        }
    }

    /// Where both are named in one scene, or else where each comes first.
    private func near(_ one: ItemID, _ two: ItemID) -> [Passage] {
        let first = people[one]!.entity.mentions, second = people[two]!.entity.mentions
        let scenes = Set(second.map(\.spot.scene)), shared = first.first { scenes.contains($0.spot.scene) }?.spot.scene
        return [first, second].compactMap { mentions in (mentions.first { $0.spot.scene == shared } ?? mentions.first)?.passage }
    }

    // MARK: Who may be who

    /// Those of some whom somebody may be.
    private func narrowed(_ id: ItemID, _ options: [ItemID]) -> [ItemID] {
        let one = people[id]!
        let possible = options.filter { mayBeOne(one, people[$0]!) }
        // "Sir William" is Sir William Lucas, before he is any other William.
        let alike = possible.filter { other in
            one.names.contains { name in people[other]!.names.contains { !name.titles.isEmpty && $0.titles == name.titles && $0.first == name.first && $0.first != nil } }
        }
        if !alike.isEmpty { return alike }
        // Whoever the bare name was found to mean wherever only one of them appears.
        let called = possible.filter { !people[$0]!.bare.isDisjoint(with: one.bare) }
        return one.bare.isEmpty || called.isEmpty ? possible : called
    }

    private func mayBeOne(_ one: Person, _ two: Person) -> Bool {
        // The text says that there are two of that name, and which is which is asked by itself.
        if let shared = record.sharedName(of: one.id), shared.all.contains(two.id) { return false }
        if let first = one.pronoun, let second = two.pronoun, first != second { return false }
        if !one.husbands.isEmpty, !two.husbands.isEmpty, one.husbands.isDisjoint(with: two.husbands) { return false }
        // Spoken of by a rank or not. Without any title it may be left out, but not by everybody.
        if two.hasRank, !one.hasRank { return false }
        if one.hasRank, !two.hasRank, !two.titles.isEmpty { return false }
        // Whoever marries has another name.
        let titles = [one.titles, two.titles]
        if titles.contains(where: { !$0.isDisjoint(with: LanguageRules.misses) }), titles.contains(where: { !$0.isDisjoint(with: LanguageRules.wives) }) { return false }
        if !one.firsts.isEmpty, !two.firsts.isEmpty, !one.firsts.contains(where: { first in two.firsts.contains { Self.fits(first, $0) } }) { return false }
        // "Mr. Tom" is Tom Marsh, and "Colonel Tom" is not Mr. Tom Marsh.
        if !one.families.isEmpty, !two.families.isEmpty, one.families.isDisjoint(with: two.families) {
            guard !one.families.isDisjoint(with: two.firsts), two.titles.isEmpty || !two.titles.isDisjoint(with: one.titles) else { return false }
        }
        // Where John has a mother in the book, "Mrs. Vance" is as likely she as his wife, "Mrs. John Vance".
        if let husband = husbands[two.id].flatMap({ people[$0] }), isParent(one, of: husband) { return false }
        return !isParent(one, of: two) && !isParent(two, of: one) && !areTwo(one.id, two.id)
    }

    /// Where Samir Haddad has a father in the book, Mr. Haddad is most likely him.
    private func isParent(_ one: Person, of two: Person) -> Bool {
        guard one.firsts.isEmpty, one.bare.isEmpty, !two.firsts.isEmpty, let kin = kin[two.id] else { return false }
        return !one.titles.isDisjoint(with: LanguageRules.misters) && kin.contains("father") || !one.titles.isDisjoint(with: LanguageRules.wives) && kin.contains("mother")
    }

    /// Whether the book shows them as two people. Somebody is called two things in one sentence now and then, but not again and again.
    private func areTwo(_ one: ItemID, _ two: ItemID) -> Bool { sideBySide.contains(Two(one, two)) || together[Two(one, two), default: 0] > 4 }

    private static func fits(_ one: String, _ two: String) -> Bool {
        one == two || LanguageRules.areKnownForms(one, two) || min(one.count, two.count) == 1 && one.first == two.first
    }

    /// "Lizzy" and "Elizabeth", where nothing speaks against it: another family name, another pronoun, or one sentence with both.
    private func shortForms(besides asked: Set<ItemID>, _ pairs: Set<Two>) -> [(ItemID, [ItemID], WorldID)] {
        /// Only names that may be first names.
        func called(_ person: Person) -> Set<String> { person.firsts.union(person.bare) }
        let all = record.entities.compactMap { people[$0.id] }
        var found: [(ItemID, [ItemID], WorldID)] = [], done: Set<Two> = []
        for one in all where !asked.contains(one.id) {
            let short = called(one)
            let others = all.filter { other in
                other.id != one.id && other.entity.world == one.entity.world && !other.hasRank && !one.hasRank
                    && short.isDisjoint(with: called(other)) && short.contains { name in called(other).contains { LanguageRules.areKnownForms(name, $0) } }
                    && mayBeOne(one, other) && together[Two(one.id, other.id)] == nil && !pairs.contains(Two(one.id, other.id))
            }
            // The full name is asked about before another short one, and a short one never the other way round. Without the full
            // one in the book, Eliza and Betty have to share a family name, or nothing at all speaks for it.
            let full = others.filter { other in short.contains { !LanguageRules.fullNames(behind: $0).isDisjoint(with: called(other)) } }
            let isShort = short.contains { !LanguageRules.fullNames(behind: $0).isEmpty }
            guard isShort else { continue }
            let options = (full.isEmpty ? others.max { $0.entity.mentions.count < $1.entity.mentions.count }.map { [$0] } ?? [] : full).map(\.id)
            guard !options.isEmpty, !full.isEmpty || !one.families.isDisjoint(with: people[options[0]]!.families), options.count > 1 || done.insert(Two(one.id, options[0])).inserted else { continue }
            found.append((one.id, options, one.entity.world))
        }
        return found
    }

    /// "Miss de Bourgh" and "Miss De Bourgh".
    private func sameButForCapitals() -> [(ItemID, ItemID, WorldID)] {
        let all = record.entities.compactMap { people[$0.id] }
        return all.indices.flatMap { index in
            all[..<index].compactMap { other in
                let one = all[index]
                guard one.entity.world == other.entity.world, !Set(one.names.filter { $0.only == nil }).isDisjoint(with: other.names), mayBeOne(one, other) else { return nil }
                return (one.id, other.id, one.entity.world)
            }
        }
    }
}

// MARK: - Ties

extension WhoIsWho {
    /// What each relation is called from either end, and which of the two the word speaks of.
    private static let halves: [(Relation, one: [String: String?], two: [String: String?])] = [
        (.married, ["husband": "he", "wife": "she"], ["husband": "he", "wife": "she"]),
        // The parent has a daughter, and the child has a mother.
        (.parent, ["daughter": "she", "son": "he", "child": nil], ["mother": "she", "father": "he", "parent": nil]),
        (.siblings, ["sister": "she", "brother": "he", "twin": nil], ["sister": "she", "brother": "he", "twin": nil]),
    ]

    /// What somebody is to one of the two, by the words of the book where it has any: "her brother".
    /// - Parameters:
    ///   - isFirst: whether the other one is the first of the two, such as the parent.
    ///   - word: what the first is to the second, if the relation doesn't say it.
    func relative(_ other: ItemID, of id: ItemID, _ relation: Relation, isFirst: Bool, word: String?) -> Relative {
        let words: [String: String?], neutral: String, byPronoun: [String: String]
        switch relation {
        case .married: (words, neutral, byPronoun) = (Self.halves[0].one, "spouse", ["she": "wife", "he": "husband"])
        case .parent where isFirst: (words, neutral, byPronoun) = (Self.halves[1].two, "parent", ["she": "mother", "he": "father"])
        case .parent: (words, neutral, byPronoun) = (Self.halves[1].one, "child", ["she": "daughter", "he": "son"])
        case .siblings: (words, neutral, byPronoun) = (Self.halves[2].one, "sibling", ["she": "sister", "he": "brother"])
        case .engaged: (words, neutral, byPronoun) = ([:], "fiancé", ["she": "fiancée"])
        case .family where word == nil: return Relative(word: "relative")
        case .friends: return Relative(word: "friend")
        case .enemies: return Relative(word: "enemy")
        case .worksFor: return Relative(word: isFirst ? "employee" : "employer")
        default: return Relative(word: word ?? relation.name.string, isOfOther: isFirst)
        }
        if let pronoun = people[other]?.pronoun, let word = byPronoun[pronoun] { return Relative(word: word) }
        // A sister is a daughter, and the book needn't say that as well.
        let pronouns = Set(Self.halves.flatMap { [$0.one, $0.two] }.flatMap { table in (called[other] ?? []).compactMap { table[$0] ?? nil } })
        if pronouns.count == 1, let word = byPronoun[pronouns.first!] { return Relative(word: word) }
        return Relative(word: relatives[id]?.lazy.compactMap { word, _ in words[word] == nil ? nil : word }.first ?? neutral)
    }

    /// What the rules know for certain, and what only the author can say: by name, in one place, and from two halves.
    /// - Parameters:
    ///   - said: what the book says in one place, and what a model says it does.
    ///   - open: what is asked about who is who.
    func allTies(_ said: [Tie], besides open: [MemoryQuestion]) -> [Tie] {
        // Whether they are two people at all comes first.
        let maybeOne = open.flatMap { question -> [Set<ItemID>] in
            switch question.subject {
            case .same(let one, let two): [[one, two]]
            case .which(let one, let options): options.map { [one, $0] }
            case .kind, .shared, .meant, .inside: []
            }
        }
        return marriages() + said.filter { $0.isShown || !maybeOne.contains($0.both) } + ties(besides: open)
    }

    /// "Mrs. John Vance" is John Vance's wife. The name says it, so there is nothing to ask, unless there are two of them.
    func marriages() -> [Tie] {
        record.entities.compactMap { entity in
            guard let wife = people[entity.id], let name = wife.names.first(where: { $0.husband != nil }), wife.husbands.count == 1 else { return nil }
            let men = record.entities.compactMap { people[$0.id] }.filter { other in
                other.id != wife.id && other.entity.world == entity.world && other.pronoun == "he"
                    && other.names.contains { $0.first == name.husband && $0.family == name.family }
            }
            guard men.count == 1, let words = entity.mentions.first(where: { PersonName($0.passage.quote.string, titleWords: record.titleWords)?.titles == name.titles })?.passage else { return nil }
            return Tie(men[0].id, wife.id, .married, in: entity.world, quotes: [words], basis: .name)
        }
    }

    /// Two who are most likely family, because each of them has somebody the other may be: her husband, and his wife.
    /// Only ever a question. That two people have one name doesn't make them anything to each other.
    /// - Parameter open: what is asked about who is who. Whoever may be somebody else is nobody's sister yet.
    private func ties(besides open: [MemoryQuestion]) -> [Tie] {
        let unclear = Set(open.compactMap { question in
            switch question.subject { case .same(let one, _), .which(let one, _): one; case .kind, .shared, .meant, .inside: nil }
        })
        let all = record.entities.compactMap { people[$0.id] }.filter { !unclear.contains($0.id) && $0.entity.kind == .known(.person) && relatives[$0.id] != nil }
        let marriages = marriages(), known = Set(marriages.map { Two($0.one, $0.two) }), married = Set(marriages.flatMap { [$0.one, $0.two] })
        var found: [Tie] = []
        for (index, first) in all.enumerated() {
            for second in all[(index + 1)...] where first.entity.world == second.entity.world && !first.families.isDisjoint(with: second.families) {
                let ties = [(first, second), (second, first)].lazy.flatMap { one, two in
                    Self.halves.compactMap { relation, hasOne, hasTwo -> Tie? in
                        // The word on the one's card has to fit the other, and the other way round.
                        guard let words = relatives[one.id]!.first(where: { word, _ in hasOne[word].map { $0 == nil || two.pronoun == nil || $0 == two.pronoun } ?? false }),
                              let others = relatives[two.id]!.first(where: { word, _ in hasTwo[word].map { $0 == nil || one.pronoun == nil || $0 == one.pronoun } ?? false }) else { return nil }
                        // Whoever married into a name has it from nobody but her husband. Her sisters and her mother have another.
                        if relation == .siblings && (one.isByMarriage || two.isByMarriage) || relation == .parent && two.isByMarriage { return nil }
                        // Husband and wife go by one name, and so do brother and sister. Only "Mr." and "Mrs." tell them apart.
                        if relation == .married, married.contains(one.id) || married.contains(two.id) { return nil }
                        if relation == .married, ![one, two].allSatisfy({ !$0.titles.isDisjoint(with: LanguageRules.misters.union(LanguageRules.wives).union(["sir", "lady", "lord"])) }) { return nil }
                        return Tie(one.id, two.id, relation, in: one.entity.world, quotes: [words.1, others.1], basis: .halves)
                    }
                }
                // The book says it in one place, so there is nothing to ask.
                if named.contains(Two(first.id, second.id)) || known.contains(Two(first.id, second.id)) { continue }
                // Two ways to be family are one too many to guess.
                if Set(ties.map(\.relation)).count == 1, let tie = ties.first { found.append(tie) }
            }
        }
        return found
    }
}
