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

    /// Who may be whoever tells this section: whom others speak to there when they answer comes first, then whoever tells something else,
    /// and then everybody in the book.
    public func mayTell(_ section: SectionID) -> [ItemID] {
        let now = narration.teller(of: section).who
        let all = order.filter { entity($0).map { $0.isNamed && $0.kind != .known(.place) && .item($0.id) != now && $0.world == project.world(of: section) } ?? false }
        let likely = (narration.whoMayTell(section) + narration.tellers.compactMap(\.who.item)).filter(all.contains).uniqued()
        return likely + all.filter { !likely.contains($0) }
    }

    /// The chapters a row of the contents stands for when it is about who tells them: itself, or all there are in a part. None for what
    /// nobody tells, such as a dedication or a script.
    public static func chapters(in sections: [SectionID], of project: Project) -> [SectionID] {
        let silent = Pieces.outsideTheStory.union([.act, .script, .castList])
        let all = sections.flatMap { id in project.sections[id]?.header.role == .part ? project.outline.node(id)?.all ?? [id] : [id] }.uniqued()
        return all.filter { id in project.sections[id].map { $0.header.role != .part && !silent.contains($0.header.role) } ?? false }
    }
}

extension BookReader {
    /// Whoever tells this section is this one, and with it whatever else the same one tells. An earlier answer is replaced. One undo.
    public func keep(teller who: Teller, of section: SectionID) throws {
        guard let reading, session.project.stillHas(.section(section)), !reading.narration.sections(like: section).isEmpty else { throw AnswerProblem.wordsChanged }
        let same = reading.narration.places(like: section), all = Set(same.all.map(Subject.init))
        let named = try self.named(who, in: session.project.world(of: section))
        try session.change(Self.undoName) { project, ids in
            for decision in project.decisions where decision.kind == .toldBy && decision.places.contains(where: all.contains) { project.removeDecision(decision.id) }
            try project.keep(named, tells: same.toSay.map(Subject.init).filter(project.stillHas), ids: &ids)
            return nil
        }
    }

    /// Who tells these chapters, and nothing of what else the same one tells. They may have no text yet. One undo for all of them.
    /// - Parameter who: nil to let the reading work it out.
    public func keep(teller who: Teller?, ofOnly sections: [SectionID]) throws {
        guard let reading else { throw AnswerProblem.wordsChanged }
        let project = session.project, sections = sections.filter { project.stillHas(.section($0)) }, places = sections.map(Subject.section)
        guard let first = sections.first, sections.allSatisfy({ project.world(of: $0) == project.world(of: first) }) else { throw AnswerProblem.wordsChanged }
        let said = project.decisions.filter { $0.isAboutTelling && $0.places.contains(where: project.within(sections).contains) }
        if who == nil, said.isEmpty { return }
        let named = try who.map { try self.named($0, in: project.world(of: first)) }
        try session.change(Self.undoName) { project, ids in
            // What was said of a scene in them would count more.
            project.letGo(project.within(sections), heir: reading.nextTold, ids: &ids)
            guard let named else { return nil }
            project.addDecision(.toldApart, about: places, ids: &ids)
            try project.keep(named, tells: places, ids: &ids)
            return nil
        }
    }

    /// Somebody else tells this section. What the author said of the others the same one tells stays. One undo.
    public func keepApart(_ section: SectionID) throws {
        guard let reading, session.project.stillHas(.section(section)) else { throw AnswerProblem.wordsChanged }
        try session.change(Self.undoName) { project, ids in
            project.letGo([.section(section)], heir: reading.nextTold, ids: &ids)
            project.addDecision(.toldApart, about: [.section(section)], ids: &ids)
            return nil
        }
    }

    /// Somebody of the book, or somebody new. Whoever is called like somebody new is them.
    fileprivate func named(_ who: Teller, in world: WorldID) throws -> Project.Named {
        switch who {
        case .known(let id):
            guard let entity = reading?.entity(id) else { throw AnswerProblem.wordsChanged }
            return .init(id: entity.id, name: ExactString(entity.label), world: entity.world)
        case .new(let name):
            let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { throw AnswerProblem.notAnAnswer }
            let called = (reading?.record.entities ?? []).filter { $0.world == world && $0.kind != .known(.place) && $0.isCalled(name) }
            return .init(id: called.count == 1 ? called[0].id : nil, name: ExactString(called.count == 1 ? called[0].label : name), world: world)
        }
    }
}

extension BookReader {
    /// Who tells something, as the author says it.
    public enum Teller: Hashable, Sendable {
        case known(ItemID)
        /// Somebody the book doesn't name yet.
        case new(String)
    }
}

extension BookReading {
    func nextTold(_ place: Subject, isGone: Bool, isHere: (SectionID) -> Bool) -> SectionID? {
        TellingAnswer.Place(place).flatMap { narration.heir(of: $0, in: project, isGone: isGone, isHere: isHere) }
    }
}

extension Project {
    fileprivate struct Named {
        /// Nil for somebody who isn't in the book yet.
        var id: ItemID?
        var name: ExactString, world: WorldID
    }

    /// These sections, and the scenes in them.
    fileprivate func within(_ ids: [SectionID]) -> Set<Subject> {
        Set(ids.flatMap { id in [.section(id)] + (sections[id]?.scenes ?? []).map { .scene($0.id) } })
    }

    fileprivate mutating func keep(_ who: Named, tells places: [Subject], ids: inout IdentityMaker) throws {
        let item = who.id ?? addItem(who.name, foundAs: .person, in: who.world, ids: &ids)
        addDecision(.toldBy, about: places + [.item(item)], names: [who.name], in: who.world, ids: &ids)
    }

    /// Takes back what was said of who tells these. What it said of other places stays, and with it whatever else the same one tells.
    fileprivate mutating func letGo(_ gone: Set<Subject>, heir: (Subject, Bool, (SectionID) -> Bool) -> SectionID?, ids: inout IdentityMaker) {
        for decision in decisions where decision.isAboutTelling && decision.places.contains(where: gone.contains) {
            removeDecision(decision.id)
            var places = decision.places.filter { !gone.contains($0) }
            if decision.kind == .toldBy, !places.contains(where: stillHas) {
                let next = decision.places.filter(gone.contains).compactMap { heir($0, false) { !gone.contains(.section($0)) && self.stillHas(.section($0)) } }.first
                if let next { places.append(.section(next)) }
            }
            // What is left may be only chapters that were deleted long ago.
            guard places.contains(where: stillHas) else { continue }
            addDecision(decision.kind, about: places + decision.subjects.filter { $0.form == .item }, names: decision.names, in: decision.world, ids: &ids)
        }
    }
}

extension Subject {
    init(_ place: TellingAnswer.Place) {
        switch place {
        case .section(let id): self = .section(id)
        case .scene(let id): self = .scene(id)
        }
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

extension Sequence where Element: Hashable {
    /// Each once, where it comes first.
    func uniqued() -> [Element] {
        var seen: Set<Element> = []
        return filter { seen.insert($0).inserted }
    }
}
