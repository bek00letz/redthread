import ProjectModel
import ProjectSession
import StoryFacts
import StoryMemory
import StoryTime

/// Why an answer was not kept. Nothing was changed.
public enum AnswerProblem: Error, Hashable, Sendable {
    /// The project file has no place for this answer yet.
    case noPlaceYet
    /// The words were changed since, and are being read again.
    case wordsChanged
}

/// What an answer becomes among the project's decisions.
private enum Kept {
    case memory(AuthorAnswer)
    case other(Decision.Kind, [Passage])
}

extension BookReader {
    /// The one place that keeps what the author says. Each call is one undo.
    ///
    /// The question is gone from `questions` at once, and back after an undo. The new reading follows.
    public func answer(_ question: BookQuestion, _ reply: Reply) throws {
        if reply == .later { return postpone(question) }
        guard question.replies.contains(reply), let reading else { throw AnswerProblem.noPlaceYet }
        func name(_ id: ItemID) throws -> String {
            guard let entity = reading.entity(id) else { throw AnswerProblem.wordsChanged }
            return entity.label
        }
        var kept: [Kept] = []
        switch (question.subject, reply) {
        case (.who(let asked), _):
            let world = asked.world
            func tie(_ one: ItemID, _ two: ItemID, _ make: (String, String, WorldID) -> AuthorAnswer) throws {
                kept.append(.memory(make(try name(one), try name(two), world)))
            }
            switch (asked.subject, reply) {
            case (.same(let one, let two), .yes):
                let implied = [one, two].first { reading.entity($0)?.isNamed == false }
                if let implied {
                    // "Her father" means him here, and somebody else elsewhere. So the answer is about these words.
                    let who = implied == one ? two : one
                    kept = try (reading.entity(implied)?.mentions ?? []).map { .memory(.mention(try now($0.passage), is: who)) }
                } else {
                    try tie(one, two) { .same($0, $1, in: $2) }
                }
            case (.same(let one, let two), _): try tie(one, two) { .different($0, $1, in: $2) }
            case (.which(let one, _), .one(let two)): try tie(one, two) { .same($0, $1, in: $2) }
            case (.which(let one, let options), _): for two in options { try tie(one, two) { .different($0, $1, in: $2) } }
            case (.kind(let one), .kind(let kind)): kept = [.memory(.kind(try name(one), kind, in: world))]
            case (.kind(let one), _): kept = [.memory(.notAName(try name(one), in: world))]
            case (.shared(let one), _): kept = [.memory(.onlyOne(try name(one), in: world))]
            case (.inside(let inner, let outer), .yes): try tie(inner, outer) { .inside($0, $1, in: $2) }
            case (.inside(let inner, let outer), _): try tie(inner, outer) { .notInside($0, $1, in: $2) }
            }
        case (.whose(let fact), _): kept = [.other(.misread, [try now(fact.words)])]
        case (.twoFacts(let pair), _): kept = [.other(.stillFits, [try now(pair.first.words), try now(pair.second.words)])]
        case (.dates(let mismatch), _): kept = [.other(.stillFits, try mismatch.passages.map(now))]
        case (.countedFrom, _): throw AnswerProblem.noPlaceYet
        }
        settled(question, by: try keep(kept))
    }

    /// Keeps something the author says without being asked, such as "these two are one".
    public func keep(_ answers: AuthorAnswer...) throws { _ = try keep(answers.map(Kept.memory)) }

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

    private func keep(_ answers: [Kept]) throws -> [DecisionID] {
        guard !answers.isEmpty else { throw AnswerProblem.wordsChanged }
        var made: [DecisionID] = []
        try session.change(Self.undoName) { project, ids in
            for answer in answers {
                switch answer {
                case .memory(let answer): made.append(project.keep(answer, ids: &ids))
                case .other(let kind, let passages): made.append(project.addDecision(kind, passages: passages, ids: &ids))
                }
            }
            return nil
        }
        return made
    }
}

// MARK: - Reading them back

extension Project {
    /// What the author said about facts, as far as the format has a place for it.
    var factAnswers: [FactAnswer] { decisions.compactMap(FactAnswer.init) }
    var timeAnswers: [TimeAnswer] { decisions.compactMap(TimeAnswer.init) }

    /// Decisions whose words the reading could not find any more.
    func lostDecisions(_ memory: ReadingReport, _ facts: FactReport, _ timeline: Timeline) -> [Decision] {
        let answers = Set(memory.unplacedAnswers), about = Set(facts.unplacedAnswers), times = Set(timeline.unplacedAnswers)
        guard !answers.isEmpty || !about.isEmpty || !times.isEmpty else { return [] }
        return decisions.filter { decision in
            let isUnplaced = AuthorAnswer(decision).map(answers.contains) == true || FactAnswer(decision).map(about.contains) == true
                || TimeAnswer(decision).map(times.contains) == true
            // In a language without rules nothing is placed, and nothing is lost either.
            return isUnplaced && !decision.passages.allSatisfy(stillReads)
        }
    }
}

extension FactAnswer {
    init?(_ decision: Decision) {
        switch (decision.kind, decision.passages.count) {
        case (.misread, 1): self = .notAFact(decision.passages[0])
        case (.stillFits, 2): self = .bothRight(decision.passages[0], decision.passages[1])
        default: return nil
        }
    }
}

extension TimeAnswer {
    init?(_ decision: Decision) {
        guard decision.kind == .stillFits, !decision.passages.isEmpty else { return nil }
        self = .fits(decision.passages)
    }
}
