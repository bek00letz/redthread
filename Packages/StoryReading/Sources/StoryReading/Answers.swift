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
    case unanswered(Decision.Kind, AskedQuestion)
}

extension BookReader {
    /// How long a question that was put off stays away.
    public static let daysUntilLater = 7

    /// The one place that keeps what the author says to a question. Each call is one undo.
    ///
    /// The question is gone from `questions` at once, and back after an undo. The new reading follows.
    public func answer(_ question: BookQuestion, _ reply: Reply) throws {
        guard question.replies.contains(reply), let reading else { throw AnswerProblem.notAnAnswer }
        settled(question, by: try keep(meaning(of: reply, to: question, reading), instead: reading.putOff[question.id]))
    }

    private func meaning(of reply: Reply, to question: BookQuestion, _ reading: BookReading) throws -> [Kept] {
        if reply == .later || reply == .notThisOne {
            var asked = AskedQuestion(question, reading.record)
            // Those that are left. A person who is only implied may be mentioned many times.
            let words = asked.passages.compactMap { place(of: $0).passage }
            guard words.isEmpty == asked.passages.isEmpty else { throw AnswerProblem.wordsChanged }
            asked.passages = words
            return [.unanswered(reply == .later ? .later : .neverAsk, asked)]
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
            case (.shared(let one), _): return [.memory(.onlyOne(try name(one), in: world))]
            case (.inside(let inner, let outer), _):
                return [try tie(inner, outer) { reply == .yes ? .inside($0, $1, in: $2) : .notInside($0, $1, in: $2) }]
            }
        case (.whose(let fact), .one(let who)): return [.fact(.fact(try now(fact.words), of: who, fact.kind), called: try name(who))]
        case (.whose(let fact), .notOne(let who)): return [.fact(.notAbout(try now(fact.words), who), called: try name(who))]
        case (.whose(let fact), _): return [.fact(.notAFact(try now(fact.words)))]
        case (.twoFacts(let pair), _): return [.fact(.bothRight(try now(pair.first.words), try now(pair.second.words)))]
        case (.dates(let mismatch), _): return [.time(.fits(try mismatch.passages.map(now)))]
        case (.countedFrom(let distance), .from(let words)): return [.time(.distance(try now(distance.passage), from: try now(words)))]
        case (.countedFrom, _): throw AnswerProblem.notAnAnswer
        }
    }

    /// Keeps something the author says without being asked, such as "these two are one".
    public func keep(_ answers: AuthorAnswer...) throws { _ = try keep(answers.map { .memory($0) }) }

    /// The same about words the author points at, such as "this is hers". The passages are of the text as it is now.
    public func keep(_ answer: FactAnswer) throws {
        let (who, words): (ItemID?, [Passage]) = switch answer {
        case .fact(let words, of: let who, _), .notAbout(let words, let who): (who, [words])
        case .notAFact(let words): (nil, [words])
        case .bothRight(let one, let two): (nil, [one, two])
        }
        guard words.allSatisfy(session.project.stillReads) else { throw AnswerProblem.wordsChanged }
        _ = try keep([.fact(answer, called: try who.map(name))])
    }

    /// The same about time, such as "the story hangs on this date".
    public func keep(_ answer: TimeAnswer) throws {
        var who: ItemID?
        let words: [Passage] = switch answer {
        case .anchor(let one), .realHistory(let one), .notADate(let one): [one]
        case .distance(let one, let two), .sameTime(let one, let two): [one, two]
        case .fits(let all): all
        case .born: []
        }
        if case .born(let id, let date, _, _) = answer {
            guard date.text != nil else { throw AnswerProblem.notAnAnswer }
            who = id
        }
        guard words.allSatisfy(session.project.stillReads) else { throw AnswerProblem.wordsChanged }
        _ = try keep([.time(answer, called: try who.map(name))])
    }

    private func name(_ id: ItemID) throws -> String {
        guard let name = reading?.entity(id)?.label ?? session.project.item(id)?.name.string else { throw AnswerProblem.wordsChanged }
        return name
    }

    /// These mentions mean somebody else with the same name. They get a card of their own.
    /// - Returns: the identity of the new one.
    @discardableResult
    public func separate(_ mentions: [Passage]) throws -> ItemID {
        let passages = try mentions.map(now)
        var new: ItemID?
        try session.change(Self.undoName) { project, ids in
            let id: ItemID = ids.make()
            for passage in passages { project.keep(.mention(passage, is: id), ids: &ids) }
            new = id
            return nil
        }
        return new!
    }

    /// Makes an item of the project out of somebody the reading found, under the same identity, so that notes can be
    /// kept with it and it no longer depends on this Mac. Only names the author has confirmed come along.
    /// - Parameter kind: what the author says it is. What was found may be unknown, or wrong.
    public func confirm(_ id: ItemID, as kind: EntityKind) throws {
        guard let entity = reading?.entity(id) else { throw AnswerProblem.wordsChanged }
        guard session.project.item(entity.id) == nil else { return }
        let (name, finding): (String, Finding) = switch kind { case .person: ("Add person", .person); case .place: ("Add place", .place) }
        try session.change(name) { project, _ in
            try project.addItem(ExactString(entity.label), id: entity.id, foundAs: finding, in: entity.world)
            try project.updateItem(entity.id) { item in
                item.otherNames = entity.names.dropFirst().filter { $0.judgement.certainty == .certain }.map { .init(ExactString($0.text)) }
            }
            return nil
        }
    }

    /// Takes an answer back, such as one whose words are gone.
    public func forget(_ answer: DecisionID) throws {
        try session.change("Forget answer") { project, _ in
            project.removeDecision(answer)
            return nil
        }
    }

    private static let undoName = "Answer"

    /// The words of a reading as they are in the text by now.
    private func now(_ passage: Passage) throws -> Passage {
        guard let found = place(of: passage).passage else { throw AnswerProblem.wordsChanged }
        return found
    }

    /// - Parameter earlier: the decision that put this question off before.
    private func keep(_ answers: [Kept], instead earlier: DecisionID? = nil) throws -> [DecisionID] {
        guard !answers.isEmpty else { throw AnswerProblem.wordsChanged }
        let comesBack = session.clock.today.adding(days: Self.daysUntilLater)
        var made: [DecisionID] = []
        try session.change(Self.undoName) { project, ids in
            if let earlier { project.removeDecision(earlier) }
            for answer in answers {
                switch answer {
                case .memory(let answer, let name): made.append(project.keep(answer, called: name, ids: &ids))
                case .fact(let answer, let name): made.append(project.keep(answer, called: name, ids: &ids))
                case .time(let answer, let name): made += project.keep(answer, called: name, ids: &ids).map { [$0] } ?? []
                case .unanswered(let kind, let asked):
                    made.append(project.addDecision(
                        kind, passages: asked.passages, answer: asked.kind.name, names: asked.names.map { ExactString($0) },
                        in: asked.names.isEmpty ? nil : asked.world, comesBack: kind == .later ? comesBack : nil, ids: &ids
                    ))
                }
            }
            return nil
        }
        return made
    }
}
