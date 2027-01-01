import ProjectModel
import StoryFacts
import StoryMemory

/// Which of several with one name is meant at each place, as far as the text and the author say. Nothing of it is kept until
/// the author is done, with `BookReader.keep(_:)`.
///
/// It goes by the same rule as the reading, `Namesakes`, so the next reading says what is shown here.
public struct Separation: Hashable, Sendable {
    public struct Person: Hashable, Sendable {
        /// Nil for one who has no card yet.
        public let id: ItemID?
        /// What the text calls them, if it tells them apart: "old Tom".
        public let byname: String?
        /// The place they were first found at, for one who has no card yet.
        public let origin: Int?
    }

    public struct Place: Hashable, Sendable {
        public let passage: Passage
        public let section: SectionID
        let spot: Mention.Spot
        let side: Side?
    }

    /// Whose card it was opened from.
    public let id: ItemID
    /// The name they share.
    public let name: String
    public let kind: FoundKind
    public private(set) var people: [Person]
    /// How many there are, as far as the text or the author says.
    public var count: Int { max(stated, people.count) }
    private let stated: Int
    /// In reading order.
    public let places: [Place]
    /// They were one so far.
    public let isNew: Bool

    private let rule: Rule
    /// What the author said before, what they say now, and what a clash or a word beside the name shows.
    private var before: [Int: Int], said: [Int: Int] = [:], seeds: [Int: Int]
    private var guesses: [Int?] = []

    private struct Rule: Hashable, Sendable {
        var name: SharedName?
        func guesses(_ places: [Place], _ settled: [Int: Int], _ people: Int) -> [Int?] {
            (name.map(Namesakes.init) ?? Namesakes(bare: 0)).guesses(places.enumerated().map { index, place in
                Namesakes.Place(spot: place.spot, section: place.section, side: place.side, settled: settled[index])
            }, people: people).map(\.person)
        }
    }

    // MARK: What it shows and takes

    /// Whom a place means. Nil if that is not clear.
    public func person(at place: Int) -> Int? { guesses[place] }
    /// Whether the author said so.
    public func isSaid(_ place: Int) -> Bool { (said[place] ?? before[place]) != nil }
    /// Whether there is anything to keep: each of them is somewhere, and something is new.
    public var isReady: Bool { Set(guesses.compactMap(\.self)).count > 1 && (isNew || !said.isEmpty) }

    /// The author says whom these places mean. The others nearby follow.
    /// - Parameter person: one more than there are is somebody new.
    public mutating func say(_ person: Int, at places: some Sequence<Int>) {
        let places = Array(places)
        if person == people.count { people.append(Person(id: nil, byname: nil, origin: places.min())) }
        for place in places { said[place] = person }
        // Somebody new who is nowhere any more is nobody.
        for gone in people.indices.dropFirst().reversed() where people[gone].id == nil && people[gone].byname == nil {
            guard !seeds.merging(settled, uniquingKeysWith: { $1 }).values.contains(gone) else { continue }
            people.remove(at: gone)
            seeds = seeds.filter { $0.value != gone }.mapValues { $0 > gone ? $0 - 1 : $0 }
            said = said.mapValues { $0 > gone ? $0 - 1 : $0 }
        }
        work()
    }

    /// The same in a newer reading, with what the author said so far. Nil if there is nothing to tell apart any more, or they
    /// were told apart in another way since.
    public func goingOn(in reading: BookReading, follow: (Passage) -> FollowedPassage) -> Separation? {
        guard var new = Separation(id, in: reading), new.isNew == isNew, new.people.compactMap(\.id) == people.compactMap(\.id) else { return nil }
        new.people += people.dropFirst(new.people.count).map { Person(id: $0.id, byname: $0.byname, origin: nil) }
        for (index, person) in said {
            guard let now = follow(places[index].passage).passage else { continue }
            guard let place = new.places.firstIndex(where: { $0.passage.block == now.block && $0.passage.range.overlaps(now.range) }) else { continue }
            new.said[place] = person
            if people[person].origin == index { new.people[person] = Person(id: nil, byname: new.people[person].byname, origin: place) }
        }
        new.work()
        return new
    }

    private var settled: [Int: Int] { before.merging(said) { $1 } }
    private mutating func work() { guesses = rule.guesses(places, seeds.merging(settled) { $1 }, people.count) }

    /// What has to be kept so that a reading comes to the same: what the author said, and beyond that only what the rule
    /// wouldn't find by itself.
    var kept: [Int: Int] {
        var kept = settled
        // Somebody besides those the text speaks of. The reading knows by one of them that they are still meant.
        if let name = rule.name, people.count > name.people.count || !name.authors.isEmpty {
            let known = name.people.indices.filter { name.people[$0] != name.first && !name.authors.contains(name.people[$0]) }
            if !kept.values.contains(where: known.contains), let place = guesses.firstIndex(where: { $0.map(known.contains) == true }) { kept[place] = guesses[place] }
        }
        while true {
            let found = rule.guesses(places, kept, people.count)
            guard let next = guesses.indices.first(where: { guesses[$0] != nil && guesses[$0] != found[$0] && kept[$0] == nil }) else { break }
            kept[next] = guesses[next]
        }
        return kept.filter { before[$0.key] != $0.value }
    }
}

extension Separation {
    init?(_ id: ItemID, in reading: BookReading) {
        guard let entity = reading.entity(id), entity.isNamed else { return nil }
        let record = reading.record, shared = record.sharedName(of: entity.id)
        let all = (shared?.all ?? [entity.id]).compactMap(record.entity)
        self.id = entity.id
        kind = entity.kind
        isNew = shared == nil
        let names = Set(all.flatMap(\.names).map(\.text)), plain = shared.map { reading.plainName(of: $0) } ?? entity.label
        name = plain
        // "Her father" is him too, but nobody else is meant by that.
        let mentions = all.flatMap { one in one.mentions.map { (who: one.id, mention: $0) } }.filter { _, mention in
            names.contains(where: mention.passage.quote.string.isSameName) || mention.passage.quote.string.first?.isLowercase != true
        }.sorted { $0.mention.spot < $1.mention.spot }
        let places = mentions.map { Place(passage: $0.mention.passage, section: $0.mention.section, spot: $0.mention.spot, side: $0.mention.side) }
        self.places = places
        rule = Rule(name: shared)
        var seeds: [Int: Int] = [:]
        if let shared {
            people = shared.people.map { id in Person(id: id, byname: record.entity(id).map(\.label).flatMap { $0 == plain ? nil : $0 }, origin: nil) }
            stated = 0
            before = Dictionary(uniqueKeysWithValues: mentions.enumerated().compactMap { index, one in
                one.mention.judgement == .author ? shared.people.firstIndex(of: one.who).map { (index, $0) } : nil
            })
        } else {
            before = [:]
            let signs = record.signsOfSeveral(entity.id), hints = [Side.elder, .younger].compactMap { side in places.firstIndex { $0.side?.direction == side } }.sorted()
            stated = signs.count
            if hints.isEmpty {
                // Two that don't match are the best reason to think of two people.
                let pair = reading.facts.pairs.first { $0.first.owner == .item(entity.id) }
                let near = [pair?.first, pair?.second].compactMap(\.self).compactMap { fact in
                    mentions.lastIndex { $0.mention.passage.block == fact.words.block && $0.mention.spot.start <= fact.words.range.upperBound }
                }
                if near.count == 2, places[near[0]].spot.scene != places[near[1]].spot.scene { seeds = [near[0]: 0, near[1]: 1] }
            } else {
                // Old Tom, young Tom, and Tom if there are three.
                for (index, place) in hints.enumerated() { seeds[place] = hints.count < stated ? index + 1 : index }
            }
            let shown = seeds
            people = (0...(shown.values.max() ?? 0)).map { person in
                let origin = shown.first { $0.value == person }?.key, side = origin.flatMap { places[$0].side }
                let byname = side.flatMap { side in signs.words.first { reading.side(of: $0) == side }?.quote.string }
                return Person(id: person == 0 ? entity.id : nil, byname: byname, origin: origin)
            }
        }
        self.seeds = seeds
        work()
    }
}

extension BookReading {
    /// The name without what tells one of them apart.
    public func plainName(of shared: SharedName) -> String {
        let names = shared.all.compactMap(record.entity).map { $0.names.map(\.text) }
        return names.first?.first { name in names.allSatisfy { $0.contains(name) } } ?? names.first?.first ?? ""
    }

    fileprivate func side(of words: Passage) -> Side? {
        record.entities.lazy.flatMap(\.mentions).first { $0.passage.block == words.block && $0.passage.range.overlaps(words.range) }?.side
    }
}

extension BookReader {
    /// All with the name of this one, place by place. Nil if there is nothing to tell apart.
    public func separation(of id: ItemID) -> Separation? {
        reading.flatMap { Separation(id, in: $0) }.flatMap { $0.places.count > 1 ? $0 : nil }
    }

    /// Keeps people or places with one name apart, as the author saw them. One undo.
    /// - Returns: the identity of each of them.
    @discardableResult
    public func keep(_ separation: Separation) throws -> [ItemID] {
        guard let reading, separation.isReady else { throw AnswerProblem.notAnAnswer }
        let kept = try places(separation)
        let names = Set(reading.entity(separation.id)?.names.map(\.text) ?? []), shared = reading.record.sharedName(of: separation.id)
        var people: [ItemID] = [], made: [DecisionID] = []
        try session.change("Keep Apart") { project, ids in
            people = separation.people.map { $0.id ?? ids.make() }
            for decision in project.decisions where decision.kind == .onlyOne && decision.names.contains(where: { names.contains(where: $0.string.isSameName) }) {
                project.removeDecision(decision.id)
            }
            made = project.keep(kept, people, first: shared?.first ?? separation.id, called: separation.name, ids: &ids)
            return nil
        }
        settleShared(separation.id, by: made)
        return people
    }

    private func places(_ separation: Separation) throws -> [(Passage, person: Int)] {
        try separation.kept.sorted { $0.key < $1.key }.map { (try now(separation.places[$0.key].passage), $0.value) }
    }

    /// Two of them are one again, or everybody with the name. What the author said about any of them holds for that one.
    /// Two with different names become one in `joinNames`. One undo.
    /// - Parameter other: who it is as well, and whose name stays. Nil for everybody with the name.
    public func join(_ id: ItemID, with other: ItemID? = nil) throws {
        if let reading, let other, reading.record.sharedName(of: reading.current(id)) == nil { return try joinNames(id, with: other) }
        guard let reading, let entity = reading.entity(id), let shared = reading.record.sharedName(of: entity.id) else { throw AnswerProblem.notAnAnswer }
        let other = other.map(reading.current), name = reading.plainName(of: shared)
        let gone: Set<ItemID>, one: ItemID, separation: Separation?
        if let other, shared.people.count > 2 {
            // The others stay who they are.
            guard var new = self.separation(of: id), let left = shared.people.first(where: { $0 == entity.id || $0 == other }),
                  let away = shared.people.last(where: { $0 == entity.id || $0 == other }), left != away,
                  let to = new.people.firstIndex(where: { $0.id == left }), let from = new.people.firstIndex(where: { $0.id == away }) else { throw AnswerProblem.notAnAnswer }
            new.say(to, at: new.places.indices.filter { new.person(at: $0) == from })
            (one, gone, separation) = (left, [away], new)
        } else {
            one = shared.first ?? shared.people[0]
            (gone, separation) = (Set(shared.all).subtracting([one]), nil)
        }
        let names = Set(shared.all.compactMap(reading.record.entity).flatMap(\.names).map(\.text)), kept = try separation.map(places)
        var made: [DecisionID] = []
        try session.change("Join") { project, ids in
            try project.handOver(gone, to: one, called: one == shared.first ? name : reading.entity(one).map(\.label).flatMap { $0 == name ? nil : $0 }, isFirst: one == shared.first, names: names, isLast: separation == nil, reading.record, ids: &ids)
            if let separation, let kept {
                made = project.keep(kept, separation.people.map { $0.id ?? one }, first: shared.first ?? one, called: name, ids: &ids)
            } else {
                made = [project.keep(.onlyOne(name, in: entity.world), ids: &ids)]
            }
            return nil
        }
        settleShared(entity.id, by: made)
    }

    /// Nothing more to ask about who has this name.
    private func settleShared(_ id: ItemID, by decisions: [DecisionID]) {
        guard !decisions.isEmpty else { return }
        for question in reading?.questions ?? [] {
            guard case .who(let asked) = question.subject, question.about.contains(id) else { continue }
            switch asked.subject {
            case .shared, .meant: settled(question, by: decisions)
            case .same, .which, .kind, .inside: break
            }
        }
    }
}

extension Project {
    /// Keeps whom each of these places means.
    /// - Parameter first: whoever had the card before there were several. Only they can be found again by the name.
    fileprivate mutating func keep(_ places: [(Passage, person: Int)], _ people: [ItemID], first: ItemID, called name: String, ids: inout IdentityMaker) -> [DecisionID] {
        places.map { passage, person in keep(.mention(passage, is: people[person]), called: people[person] == first ? name : nil, ids: &ids) }
    }

    /// Everything that belongs to some of several with one name belongs to one of them from now on, because the author says that
    /// they are one. This is the one place where it changes hands. Telling people apart moves nothing: whoever had the card keeps
    /// everything, and whoever is new begins with nothing.
    /// - Parameters:
    ///   - name: what that one is found by, if the identity should change. Nil where the name is somebody else's too.
    ///   - isFirst: they had the card before there were several.
    ///   - names: everything any of them is called.
    ///   - isLast: there are no others left, so nothing has to say which of them is meant.
    fileprivate mutating func handOver(
        _ gone: Set<ItemID>, to one: ItemID, called name: String?, isFirst: Bool, names: Set<String>, isLast: Bool, _ record: StoryRecord, ids: inout IdentityMaker
    ) throws {
        let theirs = decisions.compactMap { decision in record.meant(by: decision, in: self).map { (decision, who: $0) } }.filter { gone.contains($0.who) || $0.who == one }
        for (decision, who) in theirs {
            let isPointing = decision.kind == .mention && (decision.names.isEmpty || decision.passages.allSatisfy { names.contains(where: $0.quote.string.isSameName) })
            if isPointing, isLast {
                removeDecision(decision.id)
                continue
            }
            // "Not hers, but the other one's" is theirs now.
            let yes: Decision.Kind? = decision.kind == .notAbout ? .fact : decision.kind == .concludedNotAbout ? .concludedFact : nil
            if let yes, theirs.contains(where: { $0.0.kind == yes && $0.0.passages == decision.passages && $0.0.conclusions == decision.conclusions }) {
                removeDecision(decision.id)
                continue
            }
            guard who != one else { continue }
            removeDecision(decision.id)
            // They keep their own place, and nobody dies twice.
            if theirs.contains(where: { $0.who == one && $0.0.isInstead(of: decision) }) { continue }
            // Who is pointed at without a name is told apart from whoever has it.
            let name = decision.kind == .mention && !isFirst ? nil : name
            _ = addDecision(
                decision.kind, about: decision.subjects.map { $0.form == .item ? .item(one) : $0 }, passages: decision.passages, answer: decision.answer, names: name.map { [ExactString($0)] } ?? [],
                in: decision.world ?? (name == nil ? nil : decision.passages.first.map { world(ofBlock: $0.block) }), comesBack: decision.comesBack,
                isReal: decision.isReal, conclusions: decision.conclusions, ids: &ids
            )
        }
        // What two people are to each other. A yes to it counts more than a no, and nobody is anything to themselves.
        for decision in decisions {
            guard var answer = FamilyAnswer(decision, record, self), !answer.tie.both.isDisjoint(with: gone) else { continue }
            removeDecision(decision.id)
            func moved(_ id: ItemID, _ index: Int) -> ItemID {
                guard gone.contains(id) else { return id }
                answer.names[index] = name ?? record.entity(one)?.label ?? answer.names[index]
                return one
            }
            (answer.tie.one, answer.tie.two) = (moved(answer.tie.one, 0), moved(answer.tie.two, 1))
            let said = familyAnswers(record).filter { $0.tie.isSame(as: answer.tie) }
            if answer.tie.one == answer.tie.two || said.contains(where: { $0.isTrue || !answer.isTrue }) { continue }
            keep(answer, record, ids: &ids)
        }
        // Whoever is an item of the project has a note, and pins that belong to them. All of it follows the item.
        for other in gone {
            guard let item = item(other) else { continue }
            if self.item(one) == nil, let entity = record.entity(one) {
                try addItem(entity, as: entity.kind == .known(.place) || item.foundAs == .place ? .place : .person)
            }
            try putTogether(one, item)
        }
    }
}
