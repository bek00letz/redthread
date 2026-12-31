import ProjectModel
import StoryFacts
import StoryMemory

/// Which of two with one name is meant at each place, as far as the text and the author say. Nothing of it is kept until
/// the author is done, with `BookReader.keep(_:)`.
///
/// It goes by the same rule as the reading, `Namesakes`, so the next reading says what is shown here.
public struct Separation: Hashable, Sendable {
    public struct Person: Hashable, Sendable {
        /// Nil for one who has no card yet.
        public let id: ItemID?
        /// What the text calls them, if it tells them apart: "old Tom".
        public let byname: String?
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
    public let people: [Person]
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
    public mutating func say(_ person: Int, at places: some Sequence<Int>) {
        for place in places { said[place] = person }
        work()
    }

    /// The same in a newer reading, with what the author said so far. Nil if there is nothing to tell apart any more, or they
    /// were told apart in another way since.
    public func goingOn(in reading: BookReading, follow: (Passage) -> FollowedPassage) -> Separation? {
        guard var new = Separation(id, in: reading), new.isNew == isNew, new.people.map(\.id) == people.map(\.id) else { return nil }
        for (index, person) in said {
            guard let now = follow(places[index].passage).passage else { continue }
            if let place = new.places.firstIndex(where: { $0.passage.block == now.block && $0.passage.range.overlaps(now.range) }) { new.said[place] = person }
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
            names.contains(mention.passage.quote.string) || mention.passage.quote.string.first?.isLowercase != true
        }.sorted { $0.mention.spot < $1.mention.spot }
        let places = mentions.map { Place(passage: $0.mention.passage, section: $0.mention.section, spot: $0.mention.spot, side: $0.mention.side) }
        self.places = places
        rule = Rule(name: shared)
        var seeds: [Int: Int] = [:]
        if let shared {
            people = shared.people.map { id in Person(id: id, byname: record.entity(id).map(\.label).flatMap { $0 == plain ? nil : $0 }) }
            before = Dictionary(uniqueKeysWithValues: mentions.enumerated().compactMap { index, one in
                one.mention.judgement == .author ? shared.people.firstIndex(of: one.who).map { (index, $0) } : nil
            })
        } else {
            before = [:]
            let hints = [Side.elder, .younger].compactMap { side in places.firstIndex { $0.side == side } }.sorted()
            if hints.isEmpty {
                // Two that don't match are the best reason to think of two people.
                let pair = reading.facts.pairs.first { $0.first.owner == .item(entity.id) }
                let near = [pair?.first, pair?.second].compactMap(\.self).compactMap { fact in
                    mentions.lastIndex { $0.mention.passage.block == fact.words.block && $0.mention.spot.start <= fact.words.range.upperBound }
                }
                if near.count == 2, places[near[0]].spot.scene != places[near[1]].spot.scene { seeds = [near[0]: 0, near[1]: 1] }
            } else {
                seeds = hints.count == 2 ? [hints[0]: 0, hints[1]: 1] : [hints[0]: 1]
            }
            let shown = seeds
            func byname(_ person: Int) -> String? {
                let side = shown.first { $0.value == person }.flatMap { places[$0.key].side }
                return side.flatMap { side in record.hints[entity.id]?.first { reading.side(of: $0) == side }?.quote.string }
            }
            people = [Person(id: entity.id, byname: byname(0)), Person(id: nil, byname: byname(1))]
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
    /// Two with the name of this one, place by place. Nil if there is nothing to tell apart.
    public func separation(of id: ItemID) -> Separation? {
        reading.flatMap { Separation(id, in: $0) }.flatMap { $0.places.count > 1 ? $0 : nil }
    }

    /// Keeps two people or places with one name apart, as the author saw them. One undo.
    /// - Returns: the identity of each of them.
    @discardableResult
    public func keep(_ separation: Separation) throws -> [ItemID] {
        guard let reading, separation.isReady else { throw AnswerProblem.notAnAnswer }
        let kept = try separation.kept.sorted { $0.key < $1.key }.map { (try now(separation.places[$0.key].passage), $0.value) }
        let names = Set(reading.entity(separation.id)?.names.map(\.text) ?? []), shared = reading.record.sharedName(of: separation.id)
        // Only whoever had the card all along can be found again by the name.
        let first = shared.map { $0.bare ?? $0.before } ?? separation.id
        var people: [ItemID] = [], made: [DecisionID] = []
        try session.change("Keep Apart") { project, ids in
            people = separation.people.map { $0.id ?? ids.make() }
            for decision in project.decisions where decision.kind == .onlyOne && decision.names.contains(where: { names.contains($0.string) }) {
                project.removeDecision(decision.id)
            }
            for (passage, person) in kept {
                let id = people[person]
                made.append(project.keep(.mention(passage, is: id), called: id == first ? separation.name : nil, ids: &ids))
            }
            return nil
        }
        settleShared(separation.id, by: made)
        return people
    }

    /// Everybody with the name of this one is one again. What the author said about any of them holds for that one. One undo.
    public func join(_ id: ItemID) throws {
        guard let reading, let entity = reading.entity(id), let shared = reading.record.sharedName(of: entity.id) else { throw AnswerProblem.notAnAnswer }
        let name = reading.plainName(of: shared), all = Set(shared.all), names = Set(shared.all.compactMap(reading.record.entity).flatMap(\.names).map(\.text))
        var made: [DecisionID] = []
        try session.change("Join") { project, ids in
            func isAbout(_ decision: Decision) -> Bool { reading.record.meant(by: decision, in: project).map(all.contains) ?? false }
            let about = project.decisions.filter(isAbout)
            for decision in about {
                switch decision.kind {
                // It only said which of them is meant.
                case .mention where decision.names.isEmpty || decision.passages.allSatisfy { names.contains($0.quote.string) }: project.removeDecision(decision.id)
                // "Not hers, but the other one's" is theirs now.
                case .notAbout, .concludedNotAbout:
                    let yes: Decision.Kind = decision.kind == .notAbout ? .fact : .concludedFact
                    if about.contains(where: { $0.kind == yes && $0.passages == decision.passages && $0.conclusions == decision.conclusions }) {
                        project.removeDecision(decision.id)
                    }
                default: break
                }
            }
            made.append(project.keep(.onlyOne(name, in: entity.world), ids: &ids))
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
