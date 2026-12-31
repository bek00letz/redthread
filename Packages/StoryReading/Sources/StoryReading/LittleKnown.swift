import ProjectModel
import StoryFacts
import StoryMemory

/// A person or place the book speaks of often and says next to nothing about.
public struct LittleKnown: Hashable, Sendable {
    public let id: ItemID
    public let name: String
    public let kind: EntityKind
    /// Their name where it stands first, in the text as it is now.
    public let passage: Passage
    public let section: SectionID
}

extension BookReader {
    /// In this many paragraphs somebody has to be named before anybody wonders about them.
    static let often = 4

    /// Whom the author could say more about, in the order of the list. Where the reading is in doubt, nobody is among them:
    /// whether this is a person at all, or which of several with one name.
    public var littleKnown: [LittleKnown] {
        guard let reading else { return [] }
        let project = session.project, belongings = project.belongings, left = project.leftAlone(reading.record)
        return reading.order.compactMap(reading.entity).compactMap { entity in
            guard entity.isNamed, case .known(let kind) = entity.kind, entity.kindJudgement.certainty != .question, !left.contains(entity.id),
                  reading.record.sharedName(of: entity.id) == nil, Set(entity.mentions.map(\.passage.block)).count >= Self.often else { return nil }
            // One thing is next to nothing. What the author wrote down themselves is something, wherever they did.
            let ties = reading.record.containments.count { $0.inner == entity.id || $0.outer == entity.id }
            guard reading.facts(about: entity.id).count + ties <= 1, project.item(entity.id)?.note.isEmpty ?? true, belongings.pins(of: .item(entity.id)).isEmpty else { return nil }
            for mention in entity.mentions {
                let now = place(of: mention.passage)
                if let passage = now.passage, let section = now.section {
                    return LittleKnown(id: entity.id, name: project.item(entity.id)?.name.string ?? entity.label, kind: kind, passage: passage, section: section)
                }
            }
            return nil
        }
    }

    /// The author doesn't want to be asked about them, ever. One undo, like every answer.
    public func leaveAlone(_ id: ItemID) throws {
        guard let entity = reading?.entity(id) else { throw AnswerProblem.wordsChanged }
        try session.change(Self.undoName) { project, ids in
            _ = project.addDecision(
                .neverAsk, about: [.item(entity.id)], answer: Decision.Kind.tellMore.name, names: [ExactString(entity.label)], in: entity.world, ids: &ids
            )
            return nil
        }
    }
}

extension Decision.Kind {
    /// What was asked in a `neverAsk` about somebody: to say more about them. No decision has this kind itself, because
    /// what the author says then is a note.
    static let tellMore: Self = "tell-more"
}

extension Project {
    /// Those the author doesn't want to be asked about.
    fileprivate func leftAlone(_ record: StoryRecord) -> Set<ItemID> {
        Set(decisions.filter { $0.kind == .neverAsk && $0.answer == Decision.Kind.tellMore.name }.compactMap { record.meant(by: $0, in: self) })
    }
}
