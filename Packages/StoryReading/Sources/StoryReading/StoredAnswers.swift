import Foundation
import ProjectModel
import StoryFacts
import StoryMemory
import StoryTime

// What the author says about facts and dates is kept among the project's decisions, like what they say about names.
// This is the only place that turns the one into the other, and docs/FORMAT.md says what each kind means.

extension Project {
    /// Keeps what the author says about a fact. Whatever it contradicts is replaced.
    /// - Parameter name: what the person or place is called.
    @discardableResult
    public mutating func keep(_ answer: FactAnswer, called name: String? = nil, ids: inout IdentityMaker) -> DecisionID {
        switch answer {
        case .fact(let words, let id, let kind):
            // "Ilse's brother Tom" says something about both, so what was said about somebody else stays.
            takeBack([.fact, .notAbout], about: id, at: words)
            takeBack([.misread], at: words)
            return add(.fact, about: id, name, [words], answer: kind.name, &ids)
        case .notAbout(let words, let id):
            takeBack([.fact, .notAbout], about: id, at: words)
            return add(.notAbout, about: id, name, [words], &ids)
        case .notAFact(let words):
            takeBack([.fact, .misread], at: words)
            return addDecision(.misread, passages: [words], ids: &ids)
        case .bothRight(let one, let two): return keepFitting([one, two], &ids)
        }
    }

    /// Keeps what the author says about time. Whatever it contradicts is replaced.
    /// - Parameter name: for a birth, what the person is called.
    /// - Returns: nil if it can't be kept, because a birth needs a plain date with a year.
    @discardableResult
    public mutating func keep(_ answer: TimeAnswer, called name: String? = nil, ids: inout IdentityMaker) -> DecisionID? {
        switch answer {
        case .anchor(let words):
            let world = world(ofBlock: words.block)
            for decision in decisions where decision.kind == .timeAnchor && decision.passages.first.map({ self.world(ofBlock: $0.block) }) == world {
                removeDecision(decision.id)
            }
            takeBack([.notADate, .realHistory], at: words)
            return addDecision(.timeAnchor, passages: [words], ids: &ids)
        case .realHistory(let words):
            // The date the story hangs on moves with it, so it can't be one that stays.
            takeBack([.notADate, .realHistory, .timeAnchor], at: words)
            return addDecision(.realHistory, passages: [words], ids: &ids)
        case .notADate(let words):
            takeBack([.notADate, .realHistory, .timeAnchor, .countedFrom], at: words)
            return addDecision(.notADate, passages: [words], ids: &ids)
        // One decision, whether the words say an age or anything else.
        case .notTheirs(let words, let id): return keep(id.map { .notAbout(words, $0) } ?? FactAnswer.notAFact(words), called: name, ids: &ids)
        case .distance(let words, let from):
            takeBack([.notADate, .countedFrom], at: words)
            return addDecision(.countedFrom, passages: [words, from], ids: &ids)
        case .sameTime(let one, let two):
            for words in [one, two] { takeBack([.notADate], at: words) }
            takeBackPairs(.sameTime, [one, two])
            return addDecision(.sameTime, passages: [one, two], ids: &ids)
        case .born(let id, let date, let isReal, let world):
            guard let text = date.text else { return nil }
            for decision in decisions where decision.kind == .born && decision.world == world && decision.subjects == [.item(id)] {
                removeDecision(decision.id)
            }
            return addDecision(
                .born, about: [.item(id)], answer: ExactString(text), names: name.map { [ExactString($0)] } ?? [], in: world, isReal: isReal, ids: &ids
            )
        case .fits(let passages): return keepFitting(passages, &ids)
        }
    }

    /// Moves the births the author gave along with the story. Call it in the same change that gives the anchor its new
    /// date, so that one undo takes back both.
    public mutating func moveBirths(with consequences: Consequences, in reading: BookReading) {
        for decision in decisions where decision.kind == .born {
            guard let who = reading.record.meant(by: decision, in: self) else { continue }
            for case .born(who, let date, decision.isReal, let world) in consequences.answers where world == decision.world {
                if let text = date.text { setAnswer(ExactString(text), of: decision.id) }
            }
        }
    }

    private mutating func add(
        _ kind: Decision.Kind, about id: ItemID, _ name: String?, _ passages: [Passage], answer: ExactString = "", _ ids: inout IdentityMaker
    ) -> DecisionID {
        addDecision(
            kind, about: [.item(id)], passages: passages, answer: answer, names: name.map { [ExactString($0)] } ?? [],
            in: name == nil ? nil : world(ofBlock: passages[0].block), ids: &ids
        )
    }

    private mutating func keepFitting(_ passages: [Passage], _ ids: inout IdentityMaker) -> DecisionID {
        takeBackPairs(.stillFits, passages)
        return addDecision(.stillFits, passages: passages, ids: &ids)
    }

    /// Removes decisions whose first passage is these words.
    private mutating func takeBack(_ kinds: [Decision.Kind], about id: ItemID? = nil, at words: Passage) {
        for decision in decisions where kinds.contains(decision.kind) && decision.passages.first?.isAt(words) == true {
            if id == nil || decision.subjects == [.item(id!)] { removeDecision(decision.id) }
        }
    }

    private mutating func takeBackPairs(_ kind: Decision.Kind, _ passages: [Passage]) {
        for decision in decisions where decision.kind == kind && decision.passages.count == passages.count {
            if passages.allSatisfy({ one in decision.passages.contains { $0.isAt(one) } }) { removeDecision(decision.id) }
        }
    }
}

extension Passage {
    fileprivate func isAt(_ other: Passage) -> Bool { block == other.block && range == other.range }
}

// MARK: - Reading them back

extension Project {
    /// What the author said about facts, oldest first. Kinds this version doesn't know are left out and stay in the project.
    func factAnswers(_ record: StoryRecord) -> [FactAnswer] { decisions.compactMap { FactAnswer($0, record, self) } }
    func timeAnswers(_ record: StoryRecord) -> [TimeAnswer] { decisions.compactMap { TimeAnswer($0, record, self) } }

    /// Answers whose words the reading could not find any more, or that are about somebody it didn't find, oldest first.
    /// - Parameters:
    ///   - homes: the section of every paragraph that was read.
    ///   - isStillReading: the model may yet find whoever is missing.
    func lostAnswers(
        _ record: StoryRecord, _ memory: ReadingReport, _ facts: FactReport, _ timeline: Timeline, homes: [BlockID: SectionID], isStillReading: Bool
    ) -> [LostAnswer] {
        guard !decisions.isEmpty else { return [] }
        let answers = Set(memory.unplacedAnswers), about = Set(facts.unplacedAnswers), times = Set(timeline.unplacedAnswers)
        // A chapter this Mac can't open may have the words, and the people.
        let isWhole = outline.all.allSatisfy { sections[$0] != nil }
        return decisions.compactMap { decision in
            let isUnplaced = AuthorAnswer(decision).map(answers.contains) == true || FactAnswer(decision, record, self).map(about.contains) == true
                || TimeAnswer(decision, record, self).map(times.contains) == true
            // In a language without rules nothing is placed, and nothing is lost either.
            let lost = LostAnswer(decision, record, self, isUnplaced: isUnplaced) { !isWhole && homes[$0.block] == nil }
            return lost?.gone == nil && (isStillReading || !isWhole) ? nil : lost
        }
    }
}

extension FactAnswer {
    init?(_ decision: Decision, _ record: StoryRecord, _ project: Project) {
        let who = record.meant(by: decision, in: project)
        switch (decision.kind, decision.passages.count) {
        case (.fact, 1):
            guard let who, !decision.answer.isEmpty else { return nil }
            self = .fact(decision.passages[0], of: who, FactKind(name: decision.answer))
        case (.notAbout, 1):
            guard let who else { return nil }
            self = .notAbout(decision.passages[0], who)
        case (.misread, 1): self = .notAFact(decision.passages[0])
        case (.stillFits, 2): self = .bothRight(decision.passages[0], decision.passages[1])
        default: return nil
        }
    }
}

extension TimeAnswer {
    init?(_ decision: Decision, _ record: StoryRecord, _ project: Project) {
        let passages = decision.passages
        switch (decision.kind, passages.count) {
        case (.timeAnchor, 1): self = .anchor(passages[0])
        case (.realHistory, 1): self = .realHistory(passages[0])
        case (.notADate, 1): self = .notADate(passages[0])
        case (.notAbout, 1):
            guard let who = record.meant(by: decision, in: project) else { return nil }
            self = .notTheirs(passages[0], who)
        case (.misread, 1): self = .notTheirs(passages[0], nil)
        case (.countedFrom, 2): self = .distance(passages[0], from: passages[1])
        case (.sameTime, 2): self = .sameTime(passages[0], passages[1])
        case (.stillFits, 1...): self = .fits(passages)
        case (.born, 0):
            guard let who = record.meant(by: decision, in: project), let world = decision.world, let date = StoryDate(text: decision.answer.string)
            else { return nil }
            self = .born(who, date, isReal: decision.isReal, in: world)
        default: return nil
        }
    }
}
