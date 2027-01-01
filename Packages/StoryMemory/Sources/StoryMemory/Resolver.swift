import Foundation
import ProjectModel

/// Turns suggestions, the text and the author's answers into the story record.
///
/// It looks at everything at once and remembers nothing, so the order in which passages were read, or
/// whether they were read today or last week, cannot change the result.
struct Resolver {
    struct Result {
        var record: StoryRecord
        var identities: [String: UUID]
        var firstIdentities: [String: UUID]
        var setAside: [String]
        var unplaced: [AuthorAnswer]
    }

    let project: Project
    let blocks: [ReadBlock]
    private let answers: [AuthorAnswer]
    private let oldIdentities: [String: UUID]
    private let classes: KnownClasses
    var record = StoryRecord()
    private var identities: [String: UUID] = [:]
    private var firstIdentities: [String: UUID]
    private var taken: Set<ItemID> = []
    private var setAside: [String] = []
    private var signs: [ItemID: SharedSigns] = [:]
    /// Where the author said who is meant, in the text as it is now.
    private(set) var settledHere: Set<Passage> = []
    /// What plain rules read as a longer name and a model as a shorter one, by the longer: "Left Munich" and "Munich".
    private var shortened: [String: String] = [:]
    /// The name of two halves that a first half stands for, if it is written nowhere else or only as "the Wardens".
    private var heads: [String: String] = [:]

    init(project: Project, blocks: [ReadBlock], answers: [AuthorAnswer], cache: ReadingCache, classes: KnownClasses) {
        self.classes = classes
        self.project = project
        self.blocks = blocks
        self.answers = answers
        oldIdentities = cache.identities
        firstIdentities = cache.firstIdentities
    }

    // MARK: One world

    mutating func resolve(_ world: WorldID, claims: [Claim], opinions: [NameOpinion]) {
        var rules = AuthorRules(project: project, world: world, answers: answers)
        var dateWords: [String: Set<String>] = [:]
        for index in blocks.indices where blocks[index].world == world && dateWords[blocks[index].language.description] == nil {
            dateWords[blocks[index].language.description] = LanguageRules.dateWords(blocks[index].language.description)
        }
        let blocks = self.blocks
        let dates = { (hit: Hit) in dateWords[blocks[hit.block].language.description] ?? [] }

        let forms = collect(world, claims, &rules, allDates: dateWords.values.reduce(into: []) { $0.formUnion($1) })
        record.nameWords.formUnion(forms.nameWords)
        let judged = forms.all.map { judgedKind(of: $0, in: forms, rules) }
        let grouping = Grouping(
            forms: forms, rules: rules, kinds: judged.map(\.0), suggestions: claims.map(\.suggestion),
            opinions: opinions, heads: heads, dates: dates
        )

        // Identities first, because questions and containment name them.
        let ids = identify(grouping.groups, forms, rules, world)
        var questions: [MemoryQuestion] = []
        var places: [Int: [(hit: Hit, id: ItemID)]] = [:]
        for (var group, id) in zip(grouping.groups, ids) {
            guard let id, let main = group.links.first else { continue }
            // What the author said about one of the names holds for all of them, whatever the others look like.
            let said = group.links.first { judged[$0.form].1 == .author }
            if let said { group.kind = judged[said.form].0 }
            // Otherwise the kind comes from the name that shows it: "Corrin" shows nothing where "Mrs. Corrin" does.
            let shown = said ?? group.links.first { judged[$0.form].0 == group.kind } ?? main
            let entity = self.entity(id, group, kind: judged[shown.form].1, grouping, world)
            record.entities.append(entity)
            if entity.kind == .known(.place) {
                for (_, hit) in group.hits { places[hit.block, default: []].append((hit, id)) }
            }
            if entity.kindJudgement.certainty == .question {
                questions.append(question(.kind(id), world, entity.kindJudgement.reasons, [entity]))
            }
            if entity.kind != .known(.place), !group.isUndecided {
                signs[id] = sharedSigns(group, forms, rules, others: grouping.marked)
            }
        }
        for item in rules.items where taken.insert(item.id).inserted {
            // Known to the author, with no mention that is surely theirs.
            record.entities.append(StoryEntity(
                id: item.id, world: world, kind: .known(item.kind), kindJudgement: .author, isNamed: true,
                names: item.names.map { FoundName($0, .author) }, mentions: []
            ))
        }
        for ask in grouping.asks {
            guard let id = ids[ask.group] else { continue }
            let options = ask.options.compactMap { ids[$0] }
            guard let first = options.first else { continue }
            let subject: MemoryQuestion.Subject = options.count == 1 ? .same(id, first) : .which(id, options)
            questions.append(question(subject, world, ask.reasons, ([id] + options).compactMap(record.entity)))
        }
        questions += addImplied(world, claims, forms, grouping, ids)
        let found = Containing(blocks: blocks, places: places, forms: forms, dates: dates)
            .find(claims: claims, rules: rules) { key in
                forms[key].flatMap { form in
                    zip(grouping.groups, ids).first { group, _ in
                        group.kind == .known(.place) && !group.isUndecided && group.links.contains { $0.form == form }
                    }?.1.flatMap { id in record.entity(id)?.kind == .known(.place) ? id : nil }
                }
            }
        record.containments += found.containments
        questions += found.open.map { question(.inside($0.inner, $0.outer), world, $0.judgement.reasons, [], $0.evidence) }
        record.questions += questions
    }

    /// Every form of name, checked against the text.
    private mutating func collect(
        _ world: WorldID, _ claims: [Claim], _ rules: inout AuthorRules, allDates: Set<String>
    ) -> Forms {
        var forms = Forms(blocks: blocks, world: world)
        for claim in claims.filter({ !$0.isFromRules }) + claims.filter(\.isFromRules) { forms.take(claim) }
        forms.note(notNames: claims.flatMap(\.suggestion.notNames))
        for name in rules.names { if let form = Form(written: name) { forms.add(form, vote: rules.kinds[form.key].map(FoundKind.known) ?? .unknown) } }
        forms.remove { rules.notNames.contains($0.key) }
        // "Left Munich at noon." The rules can't know that the first word is none of the name. A model that lists Munich does,
        // if that word only has its capital from the sentence, or if the model says that it is no name.
        shortened = [:]
        for form in forms.all where form.isFromRules && form.words.count > 1 && !rules.names.contains(form.key) {
            guard let rest = forms[form.words.dropFirst().joined(separator: " ")].map({ forms.all[$0] }), !rest.isFromRules, !rest.votes.isEmpty,
                  forms.denied.contains(form.words[0]) || forms.alwaysStartsSentences(form) else { continue }
            shortened[form.key] = rest.key
        }
        forms.remove { shortened[$0.key] != nil }
        settleWholes(&forms, &rules)
        forms.deriveShorterNames { Self.kind(of: $0, rules) == .known(.person) }
        forms.remove { rules.notNames.contains($0.key) }
        forms.search()

        // A capital at the start of a sentence, a month or a weekday is not a name by itself.
        let parts = Set(forms.all.filter { $0.words.count > 1 }.flatMap(\.words))
        let junk = Set(forms.all.filter { form in
            guard form.words.count == 1, form.form == .name, !rules.names.contains(form.key) else { return false }
            if parts.contains(form.words[0]) { return false }
            return allDates.contains(form.words[0].lowercased()) || (forms.isOrdinaryWord(form) && forms.onlyStartsSentences(form))
        }.map(\.key))
        // "There were two Toms" names Tom, and nobody called Toms.
        let plurals = Set(forms.all.filter(forms.isOnlyCounted).map(\.key))
        if !junk.isEmpty || !plurals.isEmpty {
            let junk = junk.union(plurals)
            setAside += junk.sorted()
            forms.remove { junk.contains($0.key) }
            forms.search()
        }
        forms.markNamesBeforeNouns(classes)
        setAside += forms.setAside
        return forms
    }

    /// Names of two halves, and what was known about the first half before the whole was found: the author's word, and the card.
    private mutating func settleWholes(_ forms: inout Forms, _ rules: inout AuthorRules) {
        forms.settleWholes()
        heads = [:]
        let wholes = Dictionary(grouping: forms.all.filter(forms.isWhole)) { forms.head($0)?.joined(separator: " ") ?? "" }
        for (head, longer) in wholes.sorted(by: { $0.key < $1.key }) {
            // "The Duke" may be another one.
            guard !head.isEmpty, longer[0].titles.isEmpty else { continue }
            let alone = forms.alone(head, besides: longer)
            if alone == .asAName || alone == .withThe && rules.notNames.contains(head) { continue }
            for one in longer where rules.knows(head) && (one.isFromRules || !rules.notNames.contains(head)) { rules.carry(head, to: one.key, isOnly: longer.count == 1) }
            if longer.count == 1 { heads[head] = longer[0].key }
        }
        let rules = rules
        // "The Duke of Vell", where the author knows Vell, and it stands nowhere else: that it is a place counts for more.
        let hidden = Set(forms.all.filter { form in
            guard form.isFromRules, forms.isWhole(form), !rules.names.contains(form.key), let head = forms.head(form) else { return false }
            let tail = form.words.dropFirst(head.count).drop { $0.first!.isLowercase }.joined(separator: " ")
            return rules.names.contains(tail) && forms.alone(tail, besides: [form]) == .never
        }.map(\.key))
        forms.remove { hidden.contains($0.key) || rules.notNames.contains($0.key) }
    }

    /// What to go by when names are joined: the author's word, or what most passages say. Read both ways it still is
    /// what most say here, so that one slip doesn't take somebody apart. The record then says that it is not known.
    private static func kind(of form: Form, _ rules: AuthorRules) -> FoundKind {
        if let kind = rules.kinds[form.key] { return .known(kind) }
        if form.votes.isEmpty { return .unknown }
        return .known(form.votes[.person, default: 0] >= form.votes[.place, default: 0] ? .person : .place)
    }

    private func judgedKind(of form: Form, in forms: Forms, _ rules: AuthorRules) -> (FoundKind, Judgement) {
        let kind = Self.kind(of: form, rules)
        if rules.kinds[form.key] != nil { return (kind, .author) }
        let people = form.votes[.person, default: 0], places = form.votes[.place, default: 0]
        // None for a name that only the author uses.
        var sources: [Reason] = form.isFromRules || form.votes.isEmpty ? [] : [.modelSuggests]
        if form.isFromRules || form.kindByRules != nil { sources.append(.plainRules) }
        // Asked about this very word, a model said that it is no name, and none says that it is. That it was only left out means nothing.
        if form.isFromRules, forms.denied.contains(form.key) { sources.append(.modelDisagrees) }
        if kind == .unknown { return (kind, Judgement(.question, sources + [.kindUnknown])) }
        // One slip among many readings is not worth a question.
        if min(people, places) * 3 > max(people, places) { return (kind, Judgement(.question, [.readAsPersonAndPlace])) }
        if case .known(let other)? = form.kindByRules, .known(other) != kind { return (kind, Judgement(.question, [.readAsPersonAndPlace])) }
        if sources.last == .modelDisagrees { return (kind, Judgement(.question, sources)) }
        if !rules.names.contains(form.key), forms.onlyStartsSentences(form) { return (kind, Judgement(.question, sources + [.onlyStartsSentences])) }
        return (kind, Judgement(.likely, sources))
    }

    private func entity(
        _ id: ItemID, _ group: Group, kind: Judgement, _ grouping: Grouping, _ world: WorldID
    ) -> StoryEntity {
        let forms = grouping.forms, rules = grouping.rules
        // The chapter where someone first appears. Further on, only the spelling says it is the same person.
        let home = group.hits.map { blocks[$0.hit.block].chapter }.min()
        let settled = Set(group.links.map(\.form).filter { form in grouping.isSettled(form, in: group) })
        let mentions = group.hits.sorted { ($0.hit.block, $0.hit.first) < ($1.hit.block, $1.hit.first) }.map { form, hit in
            let known = forms.all[form]
            var judgement = group.links.first { $0.form == form }?.judgement ?? Judgement(.likely, [])
            if settled.contains(form), blocks[hit.block].isEnglish {
                judgement = .author
            } else if judgement == .author || blocks[hit.block].chapter != home {
                // That a name is someone's does not say that every use of it is.
                judgement = judgement.lowered(to: .likely, because: .sameSpelling)
            }
            if group.isUndecided || rules.isShared(known.key) {
                judgement = judgement.lowered(to: .question, because: .severalShareThisName)
            } else if grouping.marked.contains(form) {
                judgement = judgement.lowered(to: .likely, because: .severalShareThisName)
            }
            let mark = group.kind == .known(.place) ? nil : forms.mark(hit), side = mark?.strength == .relation ? nil : mark?.side
            if let (limit, reason) = forms.doubt(about: hit, of: known, dates: grouping.dates(hit)), side == nil || reason != .partOfALongerName && reason != .mayBeSomethingElse {
                judgement = judgement.lowered(to: limit, because: reason)
            }
            if kind.certainty == .question, let reason = kind.reasons.last {
                judgement = judgement.lowered(to: .question, because: reason)
            }
            var mention = Mention(section: blocks[hit.block].section, passage: forms.passage(hit), judgement: judgement)
            (mention.spot, mention.side) = (spot(of: mention.passage, in: hit.block), side)
            return mention
        }
        let names = group.links.map { link in
            // As it is first written in the text, so "Dr. Lee" keeps its full stop.
            let form = forms.all[link.form]
            let isItems = rules.items.contains { $0.id == id && $0.names.contains(form.key) }
            let written = form.form == .name ? form.hits.first { !$0.isShouted }.map { forms.passage($0).quote.string } : nil
            return FoundName(written ?? form.key, isItems ? .author : link.judgement)
        }
        return StoryEntity(
            id: id, world: world, kind: kind.reasons.contains(.readAsPersonAndPlace) ? .unknown : group.kind, kindJudgement: kind, isNamed: group.isNamed, names: names, mentions: mentions
        )
    }

    /// People who are only implied. "Her father" in one chapter is not "her father" in the next, so each is
    /// held apart, and whether it is someone known is a question.
    private mutating func addImplied(
        _ world: WorldID, _ claims: [Claim], _ forms: Forms, _ grouping: Grouping, _ ids: [ItemID?]
    ) -> [MemoryQuestion] {
        var found: [String: Int] = [:]
        var questions: [MemoryQuestion] = []
        for claim in claims {
            for name in claim.suggestion.names {
                guard let form = Form(written: name.written, form: name.form), form.form == .implied else { continue }
                let hits = forms.hits(of: form, in: claim.blocks)
                guard let first = hits.first else { continue }
                let chapter = blocks[first.block].section
                let key = "\(chapter)\n\(form.key)"
                let judgement = Judgement(.question, [.impliedOnly])
                let index: Int
                if let known = found[key] {
                    index = known
                } else {
                    let id = newIdentity([Self.name(key, world)], preferred: nil)
                    index = record.entities.count
                    found[key] = index
                    record.entities.append(StoryEntity(
                        id: id, world: world, kind: name.kind, kindJudgement: judgement, isNamed: false,
                        names: [FoundName(form.key, judgement)], mentions: []
                    ))
                }
                for hit in hits {
                    let mention = Mention(section: chapter, passage: forms.passage(hit), judgement: judgement)
                    if !record.entities[index].mentions.contains(mention) { record.entities[index].mentions.append(mention) }
                }
                guard let known = name.sameAs.flatMap({ forms.index(written: $0) }),
                      let group = grouping.groups.firstIndex(where: { $0.links.contains { $0.form == known } }),
                      let other = ids[group], let person = record.entity(other) else { continue }
                let one = record.entities[index]
                let asked = question(.same(one.id, other), world, [.impliedOnly, .modelSuggests], [one, person])
                if !questions.contains(where: { $0.id == asked.id }) { questions.append(asked) }
            }
        }
        return questions
    }

    // MARK: Identities

    static func name(_ key: String, _ world: WorldID) -> String { "\(world)\n\(key)" }

    /// An identity comes from the project's item, then from the last reading, then from the words themselves.
    private mutating func identify(_ groups: [Group], _ forms: Forms, _ rules: AuthorRules, _ world: WorldID) -> [ItemID?] {
        func keys(_ group: Group) -> [String] { group.links.map { forms.all[$0.form].key } }
        var ids = [ItemID?](repeating: nil, count: groups.count)
        for (index, group) in groups.enumerated() where !group.isUndecided {
            let owners = keys(group).flatMap { rules.owners[$0] ?? [] }
            if let item = owners.map({ rules.items[$0].id }).first(where: { !taken.contains($0) }) {
                ids[index] = item
                taken.insert(item)
            }
        }
        // Two who were one for a while, until the author said otherwise. The identity goes to whom it was given first.
        for (index, group) in groups.enumerated() where ids[index] == nil && !group.isUndecided && !group.links.isEmpty {
            let main = Self.name(keys(group)[0], world)
            if let old = oldIdentities[main], old == firstIdentities[main], taken.insert(ItemID(old)).inserted { ids[index] = ItemID(old) }
        }
        // Those whose main name was known come before those who only share a shorter one.
        for onlyMain in [true, false] {
            for (index, group) in groups.enumerated() where ids[index] == nil && !group.isUndecided && !group.links.isEmpty {
                let names = onlyMain ? Array(keys(group).prefix(1)) : keys(group)
                let old = names.compactMap { oldIdentities[Self.name($0, world)] }.map { ItemID($0) }.first { !taken.contains($0) }
                if let old {
                    ids[index] = old
                    taken.insert(old)
                }
            }
        }
        // A name that is now read longer or shorter: "Kelpie" is only written in "Kelpie Rock", or "Left Munich" is Munich.
        // Its card goes on under the other name.
        let read = forms.all.filter { $0.hits.isEmpty && $0.form == .name }.map { ($0.key, $0.key) } + heads.sorted { $0.key < $1.key } + shortened.sorted { $0.key < $1.key }
        let renamed = read.compactMap { old, new in oldIdentities[Self.name(old, world)].map { (key: " \(new) ", id: ItemID($0)) } }
        for (index, group) in groups.enumerated() where ids[index] == nil && !group.isUndecided && !group.links.isEmpty {
            let names = keys(group).map { " \($0) " }
            guard let old = renamed.first(where: { one in !taken.contains(one.id) && names.contains { $0.contains(one.key) } }) else { continue }
            ids[index] = old.id
            taken.insert(old.id)
        }
        var written: Set<String> = []
        for (index, group) in groups.enumerated() where !group.links.isEmpty {
            let main = Self.name(keys(group)[0], world)
            let id = newIdentity([main], preferred: ids[index])
            ids[index] = id
            written.insert(main)
        }
        for (index, group) in groups.enumerated() {
            guard let id = ids[index] else { continue }
            for key in keys(group).dropFirst().map({ Self.name($0, world) }) where written.insert(key).inserted {
                identities[key] = id.uuid
            }
        }
        return ids
    }

    mutating func newIdentity(_ keys: [String], preferred: ItemID?) -> ItemID {
        let known = [oldIdentities[keys[0]], firstIdentities[keys[0]]].compactMap { $0.map { ItemID($0) } }.first { !taken.contains($0) }
        var id = preferred ?? known ?? ReadingCache.identity(keys[0])
        var salt = 0
        while preferred == nil, taken.contains(id) {
            salt += 1
            id = ReadingCache.identity(keys[0], String(salt))
        }
        taken.insert(id)
        identities[keys[0]] = id.uuid
        if firstIdentities[keys[0]] == nil { firstIdentities[keys[0]] = id.uuid }
        return id
    }

    // MARK: Questions

    func question(
        _ subject: MemoryQuestion.Subject, _ world: WorldID, _ reasons: [Reason], _ about: [StoryEntity], _ evidence: [Passage] = []
    ) -> MemoryQuestion {
        MemoryQuestion(subject, in: world, reasons, evidence: evidence + about.compactMap { $0.mentions.first?.passage })
    }

    // MARK: The author's word on single mentions

    /// Applies what the author said about single passages, and hands over the result.
    mutating func finish() -> Result {
        var unplaced: [AuthorAnswer] = []
        // Before any words are moved to somebody new.
        let called = Dictionary(project.decisions.filter { $0.kind == .mention && !$0.names.isEmpty }.compactMap { decision in
            AuthorAnswer(decision).flatMap { answer in record.meant(by: decision, in: project).map { (answer, $0) } }
        }, uniquingKeysWith: { $1 })
        let order = Dictionary(uniqueKeysWithValues: blocks.enumerated().map { ($0.element.id, $0.offset) })
        var moved: [ItemID: [Mention: ItemID]] = [:]
        for answer in answers {
            guard case .mention(let passage, let id) = answer else { continue }
            guard let block = order[passage.block].map({ blocks[$0] }), let range = Self.find(passage, in: block.text) else {
                unplaced.append(answer)
                continue
            }
            assign(Passage(block: block.id, range: range, quote: passage.quote), in: block, to: called[answer] ?? id, order, &moved)
        }
        tellApart(signs, moved: moved)
        let items = Set(project.items.map(\.id))
        record.entities.removeAll { $0.mentions.isEmpty && !items.contains($0.id) }
        let known = Set(record.entities.map(\.id))
        record.questions.removeAll { question in
            switch question.subject {
            case .same(let one, let two), .inside(let one, let two): !known.isSuperset(of: [one, two])
            case .which(let one, let options): !known.isSuperset(of: options + [one])
            case .kind(let one), .shared(let one, _), .meant(let one, _): !known.contains(one)
            }
        }
        // Names that are gone keep their identity, in case they come back.
        return Result(
            record: record, identities: oldIdentities.merging(identities) { $1 }, firstIdentities: firstIdentities,
            setAside: Set(setAside).sorted(), unplaced: unplaced
        )
    }

    /// Where the words of an answer are now: at the same place, or at the only place that still has them.
    private static func find(_ passage: Passage, in text: String) -> Range<Int>? {
        let quote = passage.quote.string
        guard !quote.isEmpty else { return nil }
        if passage.range.upperBound <= text.utf16.count, text.words(at: passage.range) == quote { return passage.range }
        return text.onlyPlace(of: quote)
    }

    private mutating func assign(_ passage: Passage, in block: ReadBlock, to id: ItemID, _ order: [BlockID: Int], _ moved: inout [ItemID: [Mention: ItemID]]) {
        func overlaps(_ mention: Mention) -> Bool {
            mention.passage.block == passage.block && mention.passage.range.overlaps(passage.range)
        }
        // An item the author joined to another leads to the one that remains.
        let id = project.item(id)?.id ?? id
        // Whoever else has this name says what it names. Where nobody does, the author hasn't said it either.
        var kind = FoundKind.unknown, side: Side?
        for index in record.entities.indices {
            guard let old = record.entities[index].mentions.first(where: overlaps) else { continue }
            (kind, side) = (record.entities[index].kind, old.side)
            record.entities[index].mentions.removeAll(where: overlaps)
            // Someone else has this name too.
            if record.entities[index].id != id { moved[record.entities[index].id, default: [:]][old] = id }
        }
        var mention = Mention(section: block.section, passage: passage, judgement: .author)
        (mention.spot, mention.side) = (spot(of: passage, in: order[block.id] ?? 0), side)
        settledHere.insert(passage)
        let name = FoundName(passage.quote.string, .author)
        if let index = record.entities.firstIndex(where: { $0.id == id }) {
            record.entities[index].mentions.append(mention)
            record.entities[index].mentions.sort {
                (order[$0.passage.block] ?? 0, $0.passage.range.lowerBound) < (order[$1.passage.block] ?? 0, $1.passage.range.lowerBound)
            }
            if !record.entities[index].names.contains(where: { $0.text == name.text }) { record.entities[index].names.append(name) }
        } else {
            let entity = StoryEntity(
                id: id, world: block.world, kind: kind, kindJudgement: kind == .unknown ? Judgement(.question, [.kindUnknown]) : .author,
                isNamed: true, names: [name], mentions: [mention]
            )
            record.entities.append(entity)
            if kind == .unknown { record.questions.append(question(.kind(id), block.world, [.kindUnknown], [entity])) }
        }
    }
}
