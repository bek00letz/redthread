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

    /// How many the text says there are, if it does.
    var stated = 0

    enum Verdict { case several, maybe, one }

    /// Whether the text itself says that there are several, and who they are.
    var verdict: Verdict {
        if isOne { return .one }
        let sides = Set(signs.map(\.side.direction))
        let isSaid = signs.contains { $0.strength == .comparative || $0.strength == .relation } || !statements.isEmpty && !sides.isEmpty
            // With "Sr." and "Jr." they are two wherever that stands.
            || numbers.count > 1
            // "Old Tom" and "young Tom" in one scene are two. Far apart they may be one, at two ages.
            || Dictionary(grouping: signs, by: \.spot.scene).values.contains { Set($0.map(\.side.direction)).count == 2 }
        // "There were three Toms" and only one of them is ever called something else: who the others are can't be known.
        if isSaid, division.people.count >= stated { return .several }
        return isSaid || sides.count == 2 || !statements.isEmpty || !others.isEmpty ? .maybe : .one
    }

    /// How many a question asks about.
    var count: Int { max(stated, division.people.count, 2) }

    private var numbers: [Side] { (1...4).map(Side.numbered).filter { number in signs.contains { $0.side == number } } }

    /// Who they are, by what the text calls them.
    struct Division {
        enum Person { case first, new(Sign?, Side), unmarked }
        /// Whoever is new comes after the one who was there first.
        var people: [Person] = []
        var sides: [Side: Int] = [:]
        /// Who goes by the name alone. Nil if nobody does, so that a name alone may mean any of them.
        var bare: Int?
    }

    var division: Division {
        var found = Division(), seen: Set<Int> = []
        // Somebody brought in as "his grandson Tom" is new, so all the earlier ones are the other. "His son Tom" is another one again.
        var newcomers = signs.filter { if case .related(let one) = $0.side, $0.strength == .relation { seen.insert(one.distance).inserted } else { false } }
        let sides = Set(signs.map(\.side.direction))
        if newcomers.isEmpty, sides.count == 1, numbers.count < 2 { newcomers = Array(signs.prefix(1)) }
        if !newcomers.isEmpty, newcomers.count + 1 >= numbers.count {
            found.people = [.first] + newcomers.map { .new($0, $0.side) }
            for (index, one) in newcomers.enumerated() { found.sides[newcomers.count == 1 ? one.side.direction : one.side] = index + 1 }
            if Set(newcomers.map(\.side.direction)).count == 1 { found.sides[newcomers[0].side.opposite] = 0 }
            let who = Namesakes.Sides(known: found.sides, people: Set(found.people.indices))
            if !signs.contains(where: { who[$0.side] == 0 }) { found.bare = 0 }
        } else {
            let marks = numbers.count > 1 ? numbers : sides.count == 2 ? [.elder, .younger] : []
            found.people = marks.map { .new(nil, $0) }
            found.sides = Dictionary(uniqueKeysWithValues: marks.enumerated().map { ($0.element, $0.offset) })
        }
        // What each word means now holds when the author knows of more people.
        let who = Namesakes.Sides(known: found.sides, people: Set(found.people.indices))
        for side in Set(signs.map(\.side)) { if let one = who[side] { found.sides[side] = one } }
        // Old Tom, young Tom and one more.
        if found.bare == nil, !found.people.isEmpty, stated == found.people.count + 1 {
            found.bare = found.people.count
            found.people.append(.unmarked)
        }
        return found
    }

    /// What a question shows: the words that say it, and the first ones of either side.
    var evidence: [Passage] {
        let marked = [Side.elder, .younger].compactMap { side in signs.filter { $0.side.direction == side }.min { $0.spot < $1.spot } }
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
            if others.contains(form), let words = forms.otherOne(hit) {
                found.others.append(forms.passage(words))
                found.stated = max(found.stated, forms.count(words))
            }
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
        let statements = forms.statements(about: Set(found.keys))
        found.statements = statements.map(forms.passage)
        found.stated = statements.map(forms.count).reduce(found.stated, max)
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
            let known = Set(name.all)
            var seen = known
            let authors = said.sorted { $0.key.spot < $1.key.spot }.map(\.value).filter { seen.insert($0).inserted }
            if !authors.isEmpty {
                if said.values.contains(where: { $0 != holder && known.contains($0) }) {
                    // Beside those the text speaks of, the author knows one more.
                    name.people += authors
                } else {
                    // The author told them apart in their own way. Those are the people, and "old" means whom the author says it does.
                    name = SharedName(people: [holder] + authors, bare: holder)
                }
                name.authors = Set(authors)
            }
            if name.people.count > 1 {
                apply(name, entity, found, said)
            } else if found.verdict == .maybe {
                record.questions.append(question(.shared(holder, found.count), entity.world, [.severalShareThisName], [], found.evidence))
            } else if !found.isOne, !found.signs.isEmpty, entity.mentions.contains(where: { $0.side == nil }) {
                record.hints[holder] = found.evidence
            }
        }
    }

    /// The people the text speaks of. Whoever was there first keeps the card.
    private mutating func split(_ entity: StoryEntity, _ found: SharedSigns) -> SharedName {
        func new(_ which: String) -> ItemID { newIdentity(found.keys.prefix(1).map { Self.name("\($0)\n\(which)", entity.world) }, preferred: nil) }
        let division = found.division
        var name = SharedName(people: []), used: Set<String> = []
        // The first card goes to whoever was there first, or to the one with the bare name.
        var isFirstFree = !division.people.contains { if case .first = $0 { true } else { false } }
        for person in division.people {
            switch person {
            case .first: name.people.append(entity.id)
            case .new(let sign, let side):
                // The first younger one stays who that is when another one turns up.
                let direction = side.direction == .elder ? "elder" : "younger"
                let id = new(used.insert(direction).inserted ? direction : "\(side)")
                name.people.append(id)
                guard let sign else { continue }
                name.introductions[id] = sign.introduction
                if name.before == nil { (name.before, name.opening) = (entity.id, sign.spot) }
            case .unmarked:
                name.people.append(isFirstFree ? entity.id : new("bare"))
                isFirstFree = false
            }
        }
        name.sides = division.sides.mapValues { name.people[$0] }
        name.bare = division.bare.map { name.people[$0] }
        if name.bare == nil { name.rest = isFirstFree ? entity.id : new("either") }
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
        let sides = rule.sides(all, people: name.people.count)
        let everyone = name.people
        name.sides = sides.known.mapValues { everyone[$0] }
        if sides.people.count > 1 { name.people = everyone.enumerated().filter { sides.people.contains($0.offset) }.map(\.element) }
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
            mentions[guess.person.map { everyone[$0] } ?? holder, default: []].append(mention)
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
            if elsewhere.isEmpty { one.names = names(of: one, entity, name, found) { side in sides[side].map { everyone[$0] } == id } }
            if let known { record.entities[known] = one } else { record.entities.append(one) }
        }
        record.shared.append(name)
    }

    /// What one of them is called: first what tells them apart, then what they all are called.
    private func names(of one: StoryEntity, _ entity: StoryEntity, _ name: SharedName, _ found: SharedSigns, isTheirs: (Side) -> Bool) -> [FoundName] {
        // So is an item of the project. Somebody new has only the names that are written where they are meant.
        if one.id != entity.id, project.item(one.id) != nil { return one.names }
        let written = Set(one.mentions.map(\.passage.quote.string))
        let own = entity.names.filter { other in
            (one.id == entity.id || written.contains(other.text)) && Form(written: other.text)?.side.map(isTheirs) ?? true
        }
        let names = own.isEmpty ? one.names : own
        if project.item(one.id) != nil { return names }
        guard one.id != name.bare else { return names }
        let marked = found.signs.filter { isTheirs($0.side) && $0.strength != .relation }.map(\.words.quote.string)
        guard let called = marked.first(where: { $0.first?.isLowercase == true }) ?? marked.first else { return names }
        return [FoundName(called, Judgement(.likely, [.mainName]))] + names.filter { $0.text != called }
    }
}

extension Form {
    /// Which of several the name itself says, as "Old Tom" and "Tom Marsh Jr." do.
    var side: Side? {
        guard words.count > 1, form == .name else { return nil }
        return LanguageRules.sides[words[0].lowercased()] ?? LanguageRules.sideEndings[words[words.count - 1].lowercased()]
    }
}
