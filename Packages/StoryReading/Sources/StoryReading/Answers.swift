import ProjectModel
import ProjectSession
import StoryFacts
import StoryMemory
import StoryTime

/// Why an answer was not kept. Nothing was changed.
public enum AnswerProblem: Error, Hashable, Sendable {
    /// It is none of the question's `replies`, or no date that a birth can have.
    case notAnAnswer
    /// The words were changed since, and are being read again.
    case wordsChanged
}

/// What an answer becomes among the project's decisions, with what somebody is called whom it is about.
private enum Kept {
    case memory(AuthorAnswer, called: String? = nil)
    case fact(FactAnswer, called: String? = nil)
    case time(TimeAnswer, called: String? = nil)
    case family(FamilyAnswer)
    case dismissed(AskedQuestion)
}

extension BookReader {
    /// The one place that keeps what the author says to a question. Each call is one undo.
    ///
    /// The question is gone from `questions` at once, and back after an undo. The new reading follows.
    public func answer(_ question: BookQuestion, _ reply: Reply) throws {
        guard let reading, question.takes(reply, in: reading) else { throw AnswerProblem.notAnAnswer }
        settled(question, by: try keep(meaning(of: reply, to: question, reading), instead: reading.putOff[question.id]))
    }

    private func meaning(of reply: Reply, to question: BookQuestion, _ reading: BookReading) throws -> [Kept] {
        if reply == .notThisOne {
            var asked = AskedQuestion(question, reading.record)
            // Those that are left. A person who is only implied may be mentioned many times.
            let words = asked.passages.compactMap { place(of: $0).passage }
            guard words.isEmpty == asked.passages.isEmpty else { throw AnswerProblem.wordsChanged }
            asked.passages = words
            return [.dismissed(asked)]
        }
        if case .notADate(let words) = reply { return [.time(.notADate(try now(words)))] }
        switch (question.subject, reply) {
        case (.who(let asked), _):
            let world = asked.world
            func tie(_ one: ItemID, _ two: ItemID, _ make: (String, String, WorldID) -> AuthorAnswer) throws -> Kept {
                .memory(make(try name(one), try name(two), world))
            }
            switch (asked.subject, reply) {
            case (.same(let one, let two), _):
                if let implied = [one, two].first(where: { reading.entity($0)?.isNamed == false }) {
                    // "Her father" means him here, and somebody else elsewhere. So the answer is about these words.
                    let who = implied == one ? two : one, name = try name(who)
                    return try (reading.entity(implied)?.mentions ?? []).map { mention in
                        let words = try now(mention.passage)
                        return reply == .yes ? .memory(.mention(words, is: who), called: name) : .fact(.notAbout(words, who), called: name)
                    }
                }
                return [try tie(one, two) { reply == .yes ? .same($0, $1, in: $2) : .different($0, $1, in: $2) }]
            case (.which(let one, _), .one(let two)): return [try tie(one, two) { .same($0, $1, in: $2) }]
            case (.which(let one, let options), _): return try options.map { try tie(one, $0) { .different($0, $1, in: $2) } }
            case (.kind(let one), .kind(let kind)): return [.memory(.kind(try name(one), kind, in: world))]
            case (.kind(let one), _): return [.memory(.notAName(try name(one), in: world))]
            case (.shared, .several): throw AnswerProblem.notAnAnswer
            case (.shared(let one, _), _): return [.memory(.onlyOne(try name(one), in: world))]
            case (.meant(_, _), .one(let who)):
                // The others are found by the words the author points at, because the name is not only theirs.
                let first = reading.record.sharedName(of: who)?.first
                return try question.passages.map { .memory(.mention(try now($0), is: who), called: first == who ? try name(who) : nil) }
            case (.meant, _): throw AnswerProblem.notAnAnswer
            case (.inside(let inner, let outer), _):
                return [try tie(inner, outer) { reply == .yes ? .inside($0, $1, in: $2) : .notInside($0, $1, in: $2) }]
            }
        case (.whose(let fact), .one(let who)): return [.fact(.fact(try now(fact.words), of: who, fact.kind), called: try name(who))]
        case (.whose(let fact), .notOne(let who)): return [.fact(.notAbout(try now(fact.words), who), called: try name(who))]
        case (.whose(let fact), _): return [.fact(.notAFact(try now(fact.words)))]
        case (.family(let tie), _): return [.family(FamilyAnswer(tie, called: [try name(tie.one), try name(tie.two)], isTrue: reply == .yes))]
        case (.twoFacts(let pair), _): return [.fact(.bothRight(try now(pair.first.words), try now(pair.second.words), pair.first.conclusion, pair.second.conclusion))]
        case (.dates(let mismatch), _): return [.time(.fits(try mismatch.passages.map(now)))]
        case (.countedFrom(let distance), .from(let words)): return [.time(.distance(try now(distance.passage), from: try now(words)))]
        case (.countedFrom, _): throw AnswerProblem.notAnAnswer
        }
    }

    /// Keeps something the author says without being asked, such as "these two are one".
    public func keep(_ answers: AuthorAnswer...) throws { _ = try keep(answers.map { .memory($0) }) }

    /// Two with different names are one from now on, and go by the name of the second. One undo.
    func joinNames(_ id: ItemID, with other: ItemID) throws {
        guard let reading, reading.canBeOne(id, other), let one = reading.entity(other), let two = reading.entity(id) else { throw AnswerProblem.notAnAnswer }
        let made = try keep([.memory(.same(one.label, two.label, in: one.world, firstStays: true))], as: "Join")
        for question in reading.questions where question.about.contains(one.id) && question.about.contains(two.id) {
            if case .who(let asked) = question.subject {
                switch asked.subject {
                case .same, .which: settled(question, by: made)
                case .kind, .shared, .meant, .inside: break
                }
            }
        }
    }

    /// The same about words the author points at, such as "this is hers". The passages are of the text as it is now.
    /// - Parameter answers: more than one if the book says the same in several places. They are one undo.
    public func keep(_ answers: [FactAnswer]) throws {
        let kept = try answers.map { answer in
            let (who, words): (ItemID?, [Passage]) = switch answer {
            case .fact(let words, of: let who, _, _), .notAbout(let words, let who, _): (who, [words])
            case .notAFact(let words, _): (nil, [words])
            case .bothRight(let one, let two, _, _): (nil, [one, two])
            }
            guard words.allSatisfy(session.project.stillReads) else { throw AnswerProblem.wordsChanged }
            return Kept.fact(answer, called: try who.map(name))
        }
        let made = try keep(kept)
        for answer in answers {
            switch answer {
            case .notAbout(let words, let who, let conclusion): settleDoubts(about: words, conclusion, of: who, by: made)
            case .notAFact(let words, let conclusion): settleDoubts(about: words, conclusion, by: made)
            case .fact, .bothRight: break
            }
        }
    }

    public func keep(_ answer: FactAnswer) throws { try keep([answer]) }

    /// A contradiction is over as soon as one of its sides is about somebody else, or was misread.
    /// - Parameter who: nil if the words are about nobody.
    private func settleDoubts(about words: Passage, _ conclusion: Conclusion? = nil, of who: ItemID? = nil, by decisions: [DecisionID]) {
        for question in reading?.questions ?? [] {
            guard who.map(question.about.contains) ?? true else { continue }
            let isMeant = switch question.subject {
            case .twoFacts(let pair):
                [pair.first, pair.second].contains { fact in
                    guard let now = place(of: fact.words).passage else { return false }
                    var fact = fact
                    fact.words = now
                    return fact.isDenied(at: words, conclusion)
                }
            // A date is in the words themselves.
            case .dates:
                conclusion == nil && question.passages.contains { place(of: $0).passage.map { $0.block == words.block && $0.range.overlaps(words.range) } ?? false }
            case .who, .whose, .family, .countedFrom: false
            }
            if isMeant { settled(question, by: decisions) }
        }
    }

    /// The same about time, such as "the story hangs on this date".
    public func keep(_ answer: TimeAnswer) throws {
        var who: ItemID?
        let words: [Passage] = switch answer {
        case .anchor(let one), .realHistory(let one), .notADate(let one), .notTheirs(let one, _): [one]
        case .distance(let one, let two), .sameTime(let one, let two): [one, two]
        case .fits(let all): all
        case .born: []
        }
        if case .born(let id, let date, _, _) = answer {
            guard date.text != nil else { throw AnswerProblem.notAnAnswer }
            who = id
        }
        if case .notTheirs(_, let id?) = answer { who = id }
        guard words.allSatisfy(session.project.stillReads) else { throw AnswerProblem.wordsChanged }
        let made = try keep([.time(answer, called: try who.map(name))])
        switch answer {
        case .notTheirs(let words, let who): settleDoubts(about: words, of: who, by: made)
        case .notADate(let words): settleDoubts(about: words, by: made)
        case .anchor, .distance, .realHistory, .sameTime, .born, .fits: break
        }
    }

    /// The same about who is family or a friend. Whatever it settles is not asked any more.
    public func keep(_ answer: FamilyAnswer) throws {
        let made = try keep([.family(answer)])
        for question in reading?.questions ?? [] {
            let ties: [Tie] = switch question.subject {
            case .family(let tie): [tie]
            case .twoFacts(let pair): reading!.facts.ties(in: pair)
            case .who, .whose, .dates, .countedFrom: []
            }
            if ties.contains(where: answer.settles) { settled(question, by: made) }
        }
    }

    private func name(_ id: ItemID) throws -> String {
        guard let name = reading?.entity(id)?.label ?? session.project.item(id)?.name.string else { throw AnswerProblem.wordsChanged }
        return name
    }

    /// Makes an item of the project out of somebody the reading found, under the same identity, so that notes can be
    /// kept with it and it no longer depends on this Mac. Only names the author has confirmed come along.
    /// - Parameter kind: what the author says it is. What was found may be unknown, or wrong.
    public func confirm(_ id: ItemID, as kind: EntityKind) throws {
        guard let entity = reading?.entity(id) else { throw AnswerProblem.wordsChanged }
        guard session.project.item(entity.id) == nil else { return }
        try session.change(kind == .person ? "Add person" : "Add place") { project, _ in
            try project.addItem(entity, as: kind)
            return nil
        }
    }

    /// Takes an answer back, such as one whose words are gone.
    public func forget(_ answer: DecisionID) throws {
        try session.change("Let go of answer") { project, _ in
            project.removeDecision(answer)
            return nil
        }
    }

    static let undoName = "Answer"

    /// The words of a reading as they are in the text by now.
    func now(_ passage: Passage) throws -> Passage {
        guard let found = place(of: passage).passage else { throw AnswerProblem.wordsChanged }
        return found
    }

    /// - Parameter earlier: the decision that put this question off, from a version that did so.
    private func keep(_ answers: [Kept], instead earlier: DecisionID? = nil, as undoName: String = BookReader.undoName) throws -> [DecisionID] {
        guard !answers.isEmpty, let record = reading?.record else { throw AnswerProblem.wordsChanged }
        // Who is meant is clear by now, so words that changed since are only left out.
        let answers = answers.map { answer in
            guard case .family(var family) = answer else { return answer }
            family.tie.quotes = family.tie.quotes.compactMap { place(of: $0).passage }
            return .family(family)
        }
        var made: [DecisionID] = []
        try session.change(undoName) { project, ids in
            if let earlier { project.removeDecision(earlier) }
            for answer in answers {
                switch answer {
                case .memory(let answer, let name): made += try project.keepWho(answer, called: name, record, ids: &ids)
                case .fact(let answer, let name): made.append(project.keep(answer, called: name, ids: &ids))
                case .time(let answer, let name): made += project.keep(answer, called: name, ids: &ids).map { [$0] } ?? []
                case .family(let answer): made.append(project.keep(answer, record, ids: &ids))
                case .dismissed(let asked):
                    made.append(project.addDecision(
                        .neverAsk, passages: asked.passages, answer: asked.kind.name, names: asked.names.map { ExactString($0) },
                        in: asked.names.isEmpty ? nil : asked.world, conclusions: asked.conclusions, ids: &ids
                    ))
                }
            }
            return nil
        }
        return made
    }
}

extension Project {
    /// Somebody the reading found is an item from now on, under the same identity.
    mutating func addItem(_ entity: StoryEntity, as kind: EntityKind) throws {
        try addItem(ExactString(entity.label), id: entity.id, foundAs: kind == .person ? .person : .place, in: entity.world)
        try updateItem(entity.id) { item in
            item.otherNames = entity.names.dropFirst().filter { $0.judgement.certainty == .certain }.map { .init(ExactString($0.text)) }
        }
    }
}
