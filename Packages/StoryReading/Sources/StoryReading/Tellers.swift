import ProjectModel
import ProjectSession
import StoryFacts
import StoryMemory
import StoryTime

// Who tells the book by "I". The reading finds it out as far as the book says so, and what the author says counts more. That is
// kept on chapters and not on words, so it holds however those are rewritten.

extension BookReading {
    /// Who tells it, as they are known in this reading. A card stays open when they get a name, and when their first chapter goes.
    public func current(_ who: Who) -> Who {
        switch who {
        case .item(let id): return .item(current(id))
        case .narrator(let section):
            let all = narration.tellers
            if all.contains(where: { $0.who == who }) { return who }
            if let one = all.first(where: { $0.sections.contains(section) }) { return one.who }
            let unnamed = all.filter { if case .narrator = $0.who { true } else { false } }
            return unnamed.count == 1 ? unnamed[0].who : who
        }
    }

    /// The sections somebody tells by "I", in the order of the book.
    public func told(by who: Who) -> [SectionID] {
        let who = current(who)
        return narration.tellers.first { $0.who == who }?.sections ?? []
    }

    /// Who may be whoever tells this section: whom others speak to there when they answer comes first, and then everybody in the book.
    public func mayTell(_ section: SectionID) -> [ItemID] {
        let now = narration.tellers.first { $0.sections.contains(section) }?.who, answering = narration.whoMayTell(section)
        let all = order.filter { entity($0).map { $0.isNamed && $0.kind != .known(.place) && .item($0.id) != now && $0.world == project.world(of: section) } ?? false }
        return answering.filter(all.contains) + all.filter { !answering.contains($0) }
    }
}

extension BookReader {
    /// Whoever tells this section is this one, and with it whatever else the same one tells. An earlier answer is replaced. One undo.
    public func keep(teller id: ItemID, of section: SectionID) throws {
        guard let reading, let entity = reading.entity(id), !reading.narration.sections(like: section).isEmpty, session.project.stillHas(.section(section)) else { throw AnswerProblem.wordsChanged }
        let same = Set(reading.narration.sections(like: section).map(Subject.section))
        try session.change(Self.undoName) { project, ids in
            for decision in project.decisions where decision.kind == .toldBy && decision.places.contains(where: same.contains) { project.removeDecision(decision.id) }
            project.addDecision(.toldBy, about: [.section(section), .item(entity.id)], names: [ExactString(entity.label)], in: entity.world, ids: &ids)
            return nil
        }
    }

    /// Somebody else tells this section. What the author said of the others the same one tells stays. One undo.
    public func keepApart(_ section: SectionID) throws {
        guard let reading, session.project.stillHas(.section(section)) else { throw AnswerProblem.wordsChanged }
        let place = Subject.section(section)
        try session.change(Self.undoName) { project, ids in
            for decision in project.decisions where decision.isAboutTelling && decision.places.contains(place) {
                project.removeDecision(decision.id)
                var places = decision.places.filter { $0 != place }
                if decision.kind == .toldBy, !places.contains(where: project.stillHas), let next = reading.nextTold(place, isHere: { $0 != section && project.stillHas(.section($0)) }) { places.append(.section(next)) }
                guard !places.isEmpty else { continue }
                project.addDecision(decision.kind, about: places + decision.subjects.filter { $0.form == .item }, names: decision.names, in: decision.world, ids: &ids)
            }
            project.addDecision(.toldApart, about: [place], ids: &ids)
            return nil
        }
    }
}

extension BookReading {
    func nextTold(_ place: Subject, isHere: (SectionID) -> Bool) -> SectionID? {
        TellingAnswer.Place(place).flatMap { narration.heir(of: $0, in: project, isHere: isHere) }
    }
}

extension TellingAnswer.Place {
    init?(_ subject: Subject) {
        switch subject.form {
        case .section: self = .section(SectionID(subject.uuid))
        case .scene: self = .scene(SceneID(subject.uuid))
        default: return nil
        }
    }
}

extension Project {
    /// What the author said about who tells it, oldest first. Whoever isn't in the book any more tells nothing, and that answer is shown as lost.
    func tellingAnswers(_ record: StoryRecord) -> [TellingAnswer] {
        decisions.compactMap { decision in
            guard decision.isAboutTelling else { return nil }
            let places = decision.places.compactMap(TellingAnswer.Place.init)
            if decision.kind == .toldApart { return TellingAnswer(decision.id, at: places, by: nil) }
            return record.meant(by: decision, in: self).flatMap(record.entity).map { TellingAnswer(decision.id, at: places, by: $0.id) }
        }
    }
}
