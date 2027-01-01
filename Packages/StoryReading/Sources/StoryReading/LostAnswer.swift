import ProjectModel
import ProjectSession
import StoryFacts
import StoryMemory
import StoryTime

/// Something the author said about words that are gone from the text, or about somebody who is. It still stands in the
/// project, and only they can say what becomes of it.
public struct LostAnswer: Hashable, Sendable, Identifiable {
    public enum Meaning: Hashable, Sendable {
        /// The words said this about somebody, or it was concluded from them.
        case fact(FactKind, Conclusion? = nil)
        /// The words meant somebody.
        case mention
        case anchor, realHistory, countedFrom, sameTime
        /// They tell a chapter or a scene by "I", or somebody else does.
        case teller, otherTeller
    }

    public let id: DecisionID
    public let meaning: Meaning
    /// Whom it is about, if they are still in the book.
    public let about: ItemID?
    /// What they are or were called.
    public let name: String?
    /// All the words it was about. Some of them may still be there. None for what was said of a chapter.
    public let words: [Passage]
    /// Which of them are gone, the first if there are two. nil if they are all there, and whoever they were about is not.
    public let gone: Int?
    /// Whether it can be put on other words. What was said about somebody who is gone has nobody to be about.
    public var canMove: Bool {
        switch meaning {
        case .fact, .mention: gone != nil && about != nil
        case .anchor, .realHistory, .countedFrom, .sameTime: gone != nil
        case .teller, .otherTeller: false
        }
    }
}

extension LostAnswer {
    /// - Parameters:
    ///   - isUnplaced: the reading could not find its words.
    ///   - canBeAway: words this Mac can't open. They may well be there.
    /// - Returns: nil for an answer that holds, and for a no. With its words gone, that has nothing left to say.
    init?(_ decision: Decision, _ record: StoryRecord, _ project: Project, isUnplaced: Bool, canBeAway: (Passage) -> Bool) {
        let meaning: Meaning? = switch decision.kind {
        case .fact: .fact(FactKind(name: decision.answer))
        case .concludedFact: .fact(FactKind(name: decision.answer), decision.concluded.first ?? nil)
        case .mention: .mention
        case .timeAnchor: .anchor
        case .realHistory: .realHistory
        case .countedFrom: .countedFrom
        case .sameTime: .sameTime
        case .toldBy: .teller
        case .toldApart: .otherTeller
        default: nil
        }
        guard let meaning, !decision.passages.contains(where: canBeAway) else { return nil }
        let entity = record.meant(by: decision, in: project).flatMap(record.entity)
        let gone = isUnplaced ? decision.passages.firstIndex { !project.stillReads($0) } : nil
        if decision.isAboutTelling {
            // Of a chapter that is deleted, nobody has to know that it was somebody else's.
            let isGone = !decision.places.contains(where: project.stillHas)
            guard isGone ? decision.kind == .toldBy || decision.places.contains(where: project.isJoined) : decision.kind == .toldBy && entity == nil else { return nil }
            (id, self.meaning, self.gone, words) = (decision.id, meaning, isGone ? 0 : nil, [])
            (about, name) = (entity?.id, entity?.label ?? decision.names.first?.string)
            return
        }
        if gone == nil {
            guard case .fact = meaning, entity == nil else { return nil }
        }
        // Which of two with one name was meant there. Where the name is gone, there is nobody to mean.
        let names = (entity?.names.map(\.text) ?? []) + decision.names.map(\.string)
        if case .mention = meaning, decision.names.isEmpty || decision.passages.allSatisfy({ passage in names.contains { $0.isSameName(as: passage.quote.string) } }) { return nil }
        id = decision.id
        self.meaning = meaning
        self.gone = gone
        words = decision.passages
        about = entity?.id
        name = entity?.label ?? decision.names.first?.string
    }
}

extension BookReader {
    /// What the author said about words that are gone, without what was settled since the reading.
    public var lostAnswers: [LostAnswer] {
        let all = reading?.lostAnswers ?? []
        return all.isEmpty ? [] : all.filter { lost in session.project.decisions.contains { $0.id == lost.id } }
    }

    /// The same answer, about other words from now on. One undo.
    /// - Parameter words: in the text as it is now.
    public func move(_ lost: LostAnswer, to words: Passage) throws {
        guard lost.canMove, let gone = lost.gone else { throw AnswerProblem.notAnAnswer }
        guard session.project.stillReads(words), let old = session.project.decisions.first(where: { $0.id == lost.id }),
              old.passages.indices.contains(gone) else { throw AnswerProblem.wordsChanged }
        var all = old.passages
        all[gone] = words
        try session.change(Self.undoName) { project, ids in
            project.removeDecision(old.id)
            switch (lost.meaning, lost.about) {
            case (.fact(let kind, let conclusion), let who?): project.keep(.fact(words, of: who, kind, conclusion), called: lost.name, ids: &ids)
            case (.mention, let who?): project.keep(.mention(words, is: who), called: lost.name, ids: &ids)
            case (.fact, nil), (.mention, nil), (.teller, _), (.otherTeller, _): throw AnswerProblem.notAnAnswer
            case (.anchor, _): project.keep(.anchor(words), ids: &ids)
            case (.realHistory, _): project.keep(.realHistory(words), ids: &ids)
            case (.countedFrom, _): project.keep(.distance(all[0], from: all[1]), ids: &ids)
            case (.sameTime, _): project.keep(.sameTime(all[0], all[1]), ids: &ids)
            }
            return nil
        }
    }
}
