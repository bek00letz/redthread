import ProjectModel

/// What the words around a name show of how many have it.
struct SharedSigns: Sendable {
    struct Sign: Sendable {
        var side: Side
        var strength: Mark.Strength
        /// The name with the words that mark it.
        var words: Passage
        var introduction: Passage?
        var spot: Mention.Spot
    }

    /// One for each place where something beside the name tells them apart.
    var signs: [Sign] = []
    /// "There were two Toms."
    var statements: [Passage] = []
    /// "The other Ann"
    var others: [Passage] = []
    /// The author said that there is only one.
    var isOne = false
    /// Every way the name is written, the main one first.
    var keys: [String] = []

    enum Verdict { case several, maybe, one }

    /// Whether the text itself says that there are several.
    var verdict: Verdict {
        if isOne { return .one }
        let sides = Set(signs.map(\.side))
        if signs.contains(where: { $0.strength == .comparative || $0.strength == .relation }) { return .several }
        if !statements.isEmpty, !sides.isEmpty { return .several }
        // With "Sr." and "Jr." they are two wherever that stands.
        if Set(signs.filter { $0.strength == .suffix }.map(\.side)).count == 2 { return .several }
        // "Old Tom" and "young Tom" in one scene are two. Far apart they may be one, at two ages.
        if Dictionary(grouping: signs, by: \.spot.scene).values.contains(where: { Set($0.map(\.side)).count == 2 }) { return .several }
        return sides.count == 2 || !statements.isEmpty || !others.isEmpty ? .maybe : .one
    }

    /// What a question shows: the words that say it, and the first ones of either side.
    var evidence: [Passage] {
        let marked = [Side.elder, .younger].compactMap { side in signs.filter { $0.side == side }.min { $0.spot < $1.spot } }
        return statements.prefix(1) + others.prefix(1) + marked.sorted { $0.spot < $1.spot }.map(\.words)
    }
}

extension Resolver {
    /// Reads the words beside every mention of one group.
    func sharedSigns(_ group: Group, _ forms: Forms, _ rules: AuthorRules, others: Set<Int>) -> SharedSigns {
        var found = SharedSigns()
        found.keys = group.links.map { forms.all[$0.form].key }
        found.isOne = found.keys.contains(where: rules.onlyOne.contains)
        for (form, hit) in group.hits {
            if others.contains(form), let words = forms.otherOne(hit) { found.others.append(forms.passage(words)) }
            guard let mark = forms.mark(hit) else { continue }
            // "Her grandson Tom" is how anybody comes into a story. Beside another Tom he is a second one.
            if mark.strength == .relation, !mark.saysAlso, !group.hits.contains(where: { $0.hit != hit && forms.areInOneSentence($0.hit, hit) }) { continue }
            func passage(_ words: ClosedRange<Int>) -> Passage {
                forms.passage(Hit(block: hit.block, first: words.lowerBound, last: words.upperBound, isShouted: false))
            }
            found.signs.append(SharedSigns.Sign(
                side: mark.side, strength: mark.strength, words: passage(mark.words), introduction: mark.introduction.map(passage),
                spot: spot(of: forms.passage(hit), in: hit.block)
            ))
        }
        found.signs.sort { $0.spot < $1.spot }
        found.statements = forms.statements(about: Set(found.keys)).map(forms.passage)
        return found
    }

    func spot(of passage: Passage, in block: Int) -> Mention.Spot {
        Mention.Spot(scene: blocks[block].scene, paragraph: block, start: passage.range.lowerBound)
    }

    /// Keeps people with one name apart where the text or the author says that there are several, and asks where it only looks so.
    /// - Parameter moved: whose mentions the author gave to whom.
    mutating func tellApart(_ signs: [ItemID: SharedSigns], moved: [ItemID: [Mention: ItemID]]) {
        for holder in record.entities.map(\.id) {
            let found = signs[holder] ?? SharedSigns(), said = moved[holder] ?? [:]
            // One that only holds what may be Ann Lee's or Ann Moe's has a question of its own.
            let isRest = record.questions.contains { if case .which(holder, _) = $0.subject { true } else { false } }
            guard !isRest, let entity = record.entity(holder) else { continue }
            var name = SharedName(people: [holder])
            if found.verdict == .several { name = split(entity, found) }
            let authors = Set(said.values).subtracting(name.all)
            if !authors.isEmpty {
                // The author told them apart in their own way. Those are the people, and "old" means whom the author says it does.
                name = SharedName(people: [holder] + authors.sorted { $0.description < $1.description }, bare: holder)
            }
            if name.people.count > 1 {
                apply(name, entity, found, said)
            } else if found.verdict == .maybe {
                record.questions.append(question(.shared(holder), entity.world, [.severalShareThisName], [], found.evidence))
            } else if !found.isOne, !found.signs.isEmpty, entity.mentions.contains(where: { $0.side == nil }) {
                record.hints[holder] = found.evidence
            }
        }
    }

    /// The people the text speaks of. Whoever was there first keeps the card.
    private mutating func split(_ entity: StoryEntity, _ found: SharedSigns) -> SharedName {
        let sides = Set(found.signs.map(\.side))
        func key(_ which: String) -> [String] { found.keys.prefix(1).map { Self.name("\($0)\n\(which)", entity.world) } }
        func key(_ side: Side) -> [String] { key(side == .elder ? "elder" : "younger") }
        var name = SharedName(people: [entity.id])
        // Somebody brought in as "his grandson Tom" is the new one, so all the earlier ones are the other.
        let newcomer = found.signs.first { $0.strength == .relation }
        if let first = newcomer ?? (sides.count == 1 ? found.signs.first : nil) {
            let id = newIdentity(key(first.side), preferred: nil)
            name.people.append(id)
            name.sides = [first.side: id, first.side.other: entity.id]
            (name.before, name.opening) = (entity.id, first.spot)
            name.introductions[id] = first.introduction
            if sides.count == 1 { name.bare = entity.id } else { name.rest = newIdentity(key("either"), preferred: nil) }
        } else {
            let elder = newIdentity(key(.elder), preferred: nil), younger = newIdentity(key(.younger), preferred: nil)
            name.people = [elder, younger]
            name.sides = [.elder: elder, .younger: younger]
            name.rest = entity.id
        }
        return name
    }

    /// Gives every place to whom it means, and keeps those open of which nobody knows.
    private mutating func apply(_ name: SharedName, _ entity: StoryEntity, _ found: SharedSigns, _ said: [Mention: ItemID]) {
        let own = name.people.firstIndex(of: entity.id)
        // "His grandson Tom" says who that one is, now that he is one of two.
        let brought = Dictionary(found.signs.map { ($0.spot, $0.side) }, uniquingKeysWith: { one, _ in one })
        let mine = entity.mentions.map { (mention: $0, settled: settledHere.contains($0.passage) ? own : nil) }
        var places = (mine + said.map { (mention: $0, settled: name.people.firstIndex(of: $1)) }).map { place in
            var place = place
            place.mention.side = brought[place.mention.spot]
            return place
        }
        places.sort { $0.mention.spot < $1.mention.spot }
        let all = places.map { Namesakes.Place(spot: $0.mention.spot, section: $0.mention.section, side: $0.mention.side, settled: $0.settled) }
        let rule = Namesakes(name), guesses = rule.guesses(all, people: name.people.count)
        var name = name
        name.sides = rule.sides(all, people: name.people.count).mapValues { name.people[$0] }
        let holder = name.bare ?? name.rest ?? entity.id, isAuthors = places.contains { $0.settled != nil }
        var mentions: [ItemID: [Mention]] = [:], asked: Set<Int> = []
        for (place, guess) in zip(places, guesses) {
            var mention = place.mention
            switch guess {
            case .settled: mention.judgement = .author
            case .shown: break
            case .near: if isAuthors { mention.judgement = mention.judgement.adding(.saidNearby) }
            case .alone: mention.judgement = mention.judgement.lowered(to: .likely, because: .severalShareThisName)
            case .open:
                mention.judgement = mention.judgement.lowered(to: .question, because: .severalShareThisName)
                // One answer speaks for the whole scene.
                if asked.insert(mention.spot.scene).inserted {
                    record.questions.append(question(.meant(holder, name.people), entity.world, [.severalShareThisName], [], [mention.passage]))
                }
            }
            mentions[guess.person.map { name.people[$0] } ?? holder, default: []].append(mention)
        }
        for id in name.all {
            let known = record.entities.firstIndex { $0.id == id }
            var one = known.map { record.entities[$0] } ?? entity
            let isOther = known != nil && id != entity.id
            one.id = id
            // The author may have joined these words to somebody who has a card already.
            let mine = mentions[id] ?? [], here = Set(mine.map(\.passage))
            let elsewhere = isOther ? one.mentions.filter { !here.contains($0.passage) } : []
            one.mentions = (elsewhere + mine).sorted { $0.spot < $1.spot }
            // Somebody with a card of their own is called what they were.
            if elsewhere.isEmpty { one.names = names(of: one, entity, name.sides.first { $0.value == id }?.key, name, found) }
            if let known { record.entities[known] = one } else { record.entities.append(one) }
        }
        record.shared.append(name)
    }

    /// What one of them is called: first what tells them apart, then what they all are called.
    private func names(of one: StoryEntity, _ entity: StoryEntity, _ side: Side?, _ name: SharedName, _ found: SharedSigns) -> [FoundName] {
        // So is an item of the project. Somebody new has only the names that are written where they are meant.
        if one.id != entity.id, project.item(one.id) != nil { return one.names }
        let written = Set(one.mentions.map(\.passage.quote.string))
        let own = entity.names.filter { other in
            (one.id == entity.id || written.contains(other.text)) && Form(written: other.text)?.side.map { $0 == side } ?? true
        }
        let names = own.isEmpty ? one.names : own
        if project.item(one.id) != nil { return names }
        guard let side, one.id != name.bare else { return names }
        let marked = found.signs.filter { $0.side == side && $0.strength != .relation }.map(\.words.quote.string)
        guard let called = marked.first(where: { $0.first?.isLowercase == true }) ?? marked.first else { return names }
        return [FoundName(called, Judgement(.likely, [.mainName]))] + names.filter { $0.text != called }
    }
}

extension Form {
    /// Which of two the name itself says, as "Old Tom" and "Tom Marsh Jr." do.
    var side: Side? {
        guard words.count > 1, form == .name else { return nil }
        return LanguageRules.sides[words[0].lowercased()] ?? LanguageRules.sideEndings[words[words.count - 1].lowercased()]
    }
}
