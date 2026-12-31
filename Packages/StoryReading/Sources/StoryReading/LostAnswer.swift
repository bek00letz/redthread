import ProjectModel
import ProjectSession
import StoryFacts
import StoryMemory
import StoryTime

/// Something the author said about words that are gone from the text. It still stands in the project, and only they can say
/// what becomes of it.
public struct LostAnswer: Hashable, Sendable, Identifiable {
    public enum Meaning: Hashable, Sendable {
        /// The words said this about somebody.
        case fact(FactKind)
        /// The words meant somebody.
        case mention
        case anchor, realHistory, countedFrom, sameTime
    }

    public let id: DecisionID
    public let meaning: Meaning
    /// Whom it is about, if they are still in the book.
    public let about: ItemID?
    /// What they are or were called.
    public let name: String?
    /// All the words it was about. Some of them may still be there.
    public let words: [Passage]
    /// Which of them are gone. The first, if there are two.
    public let gone: Int
}

extension LostAnswer {
    /// - Returns: nil for an answer whose words are all there, and for a no. With its words gone, that has nothing left to say.
    init?(_ decision: Decision, _ record: StoryRecord, _ project: Project) {
        let meaning: Meaning? = switch decision.kind {
        case .fact: .fact(FactKind(name: decision.answer))
        case .mention: .mention
        case .timeAnchor: .anchor
        case .realHistory: .realHistory
        case .countedFrom: .countedFrom
        case .sameTime: .sameTime
        default: nil
        }
        guard let meaning, let gone = decision.passages.firstIndex(where: { !project.stillReads($0) }) else { return nil }
        id = decision.id
        self.meaning = meaning
        self.gone = gone
        words = decision.passages
        let entity = record.meant(by: decision, in: project).flatMap(record.entity)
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
        guard session.project.stillReads(words), let old = session.project.decisions.first(where: { $0.id == lost.id }),
              old.passages.indices.contains(lost.gone) else { throw AnswerProblem.wordsChanged }
        var all = old.passages
        all[lost.gone] = words
        try session.change(Self.undoName) { project, ids in
            project.removeDecision(old.id)
            let who = lost.about ?? old.subjects.first.map { ItemID($0.uuid) }
            switch (lost.meaning, who) {
            case (.fact(let kind), let who?): project.keep(.fact(words, of: who, kind), called: lost.name, ids: &ids)
            case (.mention, let who?): project.keep(.mention(words, is: who), called: lost.name, ids: &ids)
            case (.fact, nil), (.mention, nil): throw AnswerProblem.notAnAnswer
            case (.anchor, _): project.keep(.anchor(words), ids: &ids)
            case (.realHistory, _): project.keep(.realHistory(words), ids: &ids)
            case (.countedFrom, _): project.keep(.distance(all[0], from: all[1]), ids: &ids)
            case (.sameTime, _): project.keep(.sameTime(all[0], all[1]), ids: &ids)
            }
            return nil
        }
    }
}
