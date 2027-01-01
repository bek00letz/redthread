import Foundation
import ProjectModel

// What the author told the memory is kept among the project's decisions, so it travels with the file, follows
// edits and renames, and can be undone. This is the only place that turns the one into the other.

extension Project {
    /// What the author told the memory, oldest first, as `MemoryReader` wants it. Decisions about other things,
    /// and answers a newer version wrote, are left out here and stay in the project.
    public var authorAnswers: [AuthorAnswer] { decisions.compactMap(AuthorAnswer.init) }

    /// Keeps an answer. An earlier one to the same question is replaced.
    /// - Parameter name: what somebody is called whom single words mean, so they are found again under another identity.
    @discardableResult
    public mutating func keep(_ answer: AuthorAnswer, called name: String? = nil, ids: inout IdentityMaker) -> DecisionID {
        for decision in decisions where AuthorAnswer(decision)?.question == answer.question { removeDecision(decision.id) }
        func add(_ kind: Decision.Kind, _ names: [String], _ world: WorldID, _ words: ExactString = "") -> DecisionID {
            addDecision(kind, answer: words, names: names.map { ExactString($0) }, in: world, ids: &ids)
        }
        switch answer {
        case .same(let one, let two, let world, let firstStays): return add(.sameThing, [one, two], world, firstStays ? .firstStays : "")
        case .different(let one, let two, let world): return add(.differentThings, [one, two], world)
        case .onlyOne(let name, let world): return add(.onlyOne, [name], world)
        case .notAName(let name, let world): return add(.notAName, [name], world)
        case .kind(let name, let kind, let world): return add(.isA, [name], world, kind.finding.name)
        case .mention(let passage, let id):
            return addDecision(
                .mention, about: [.item(id)], passages: [passage], names: name.map { [ExactString($0)] } ?? [],
                in: name == nil ? nil : world(ofBlock: passage.block), ids: &ids
            )
        case .inside(let inner, let outer, let world): return add(.inside, [inner, outer], world)
        case .notInside(let inner, let outer, let world): return add(.notInside, [inner, outer], world)
        }
    }
}

extension ExactString {
    /// Kept with two names that are one. Not the name itself, which may change.
    fileprivate static let firstStays: ExactString = "first"
}

extension Project {
    /// Those whom only the author's own word sets apart from somebody with the same name. Nothing says what they are called,
    /// because the name is the other one's too.
    var toldApart: Set<ItemID> {
        Set(decisions.filter { $0.kind == .mention && $0.names.isEmpty && $0.subjects.count == 1 }.map { ItemID($0.subjects[0].uuid) })
    }

    /// The name of whom the author said that there is only one, if these words only add "old" or "young" to it.
    fileprivate func joinedName(_ written: String, in world: WorldID) -> String? {
        guard let form = Form(written: written), form.side != nil else { return nil }
        return decisions.lazy.filter { $0.kind == .onlyOne && $0.world == world }.compactMap(\.names.first?.string).first { Form(written: $0)?.core == form.core }
    }
}

extension StoryRecord {
    /// Whom an answer means who may be known by name only: the item of the project, whoever has the identity in this
    /// reading, or whoever alone is called what the answer says. An identity may change with a rename or on another Mac.
    public func meant(by decision: Decision, in project: Project) -> ItemID? {
        // A chapter or a scene beside them is where it was said.
        let who = decision.subjects.filter { $0.form == .item }
        guard who.count == 1 else { return nil }
        return whoIsNow(ItemID(who[0].uuid), called: decision.names.first, in: decision.world, project)
    }

    /// Who somebody kept in the project is in this reading. Everything that belongs to a person or a place goes by this one rule.
    /// - Parameter name: what they are called, if they can be found by it.
    /// - Returns: the same identity if nobody is found.
    public func whoIsNow(_ id: ItemID, called name: ExactString?, in world: WorldID?, _ project: Project) -> ItemID {
        if let item = project.item(id) { return item.id }
        guard let name, let world else { return id }
        let own = entity(id)
        if let own, own.isCalled(name.string) { return id }
        // Whoever was told apart from somebody with the same name is never taken for that one.
        let apart = project.toldApart
        guard !apart.contains(id) else { return id }
        let called = entities(named: name.string, in: world).filter { !apart.contains($0.id) }, exact = called.filter { $0.label.isSameName(as: name.string) }
        // After a new name, whoever is left with a part of the old one may have the identity: a "Brandt" the author kept, once Ilse
        // Brandt is Signe Vos. Only the full name says who is meant then.
        if own != nil { return exact.count == 1 ? exact[0].id : id }
        if called.isEmpty, let plain = project.joinedName(name.string, in: world) {
            // "Old Tom" and Tom were two for a while.
            let joined = entities(named: plain, in: world)
            return joined.count == 1 ? joined[0].id : id
        }
        return called.count == 1 ? called[0].id : exact.count == 1 ? exact[0].id : id
    }
}

extension EntityKind {
    public var finding: Finding {
        switch self {
        case .person: .person
        case .place: .place
        }
    }
}

extension AuthorAnswer {
    /// What was asked, whatever the answer was.
    fileprivate enum Question: Hashable {
        /// The order of the two names makes no difference.
        case same(Set<ExactString>, WorldID)
        case onlyOne(ExactString, WorldID)
        case isName(ExactString, WorldID)
        case kind(ExactString, WorldID)
        case mention(BlockID, Range<Int>)
        case inside(ExactString, ExactString, WorldID)
    }

    fileprivate var question: Question {
        func exact(_ text: String) -> ExactString { ExactString(text) }
        return switch self {
        case .same(let one, let two, let world, _), .different(let one, let two, let world):
            .same([exact(one), exact(two)], world)
        case .onlyOne(let name, let world): .onlyOne(exact(name), world)
        case .notAName(let name, let world): .isName(exact(name), world)
        case .kind(let name, _, let world): .kind(exact(name), world)
        case .mention(let passage, _): .mention(passage.block, passage.range)
        case .inside(let inner, let outer, let world), .notInside(let inner, let outer, let world):
            .inside(exact(inner), exact(outer), world)
        }
    }

    /// Nil if the decision is about something else, or says something this version does not know.
    public init?(_ decision: Decision) {
        if decision.kind == .mention {
            guard decision.passages.count == 1, decision.subjects.count == 1, decision.subjects[0].form == .item else { return nil }
            self = .mention(decision.passages[0], is: ItemID(decision.subjects[0].uuid))
            return
        }
        guard let world = decision.world else { return nil }
        let names = decision.names.map(\.string)
        switch (decision.kind, names.count) {
        case (.sameThing, 2): self = .same(names[0], names[1], in: world, firstStays: decision.answer == .firstStays)
        case (.differentThings, 2): self = .different(names[0], names[1], in: world)
        case (.onlyOne, 1): self = .onlyOne(names[0], in: world)
        case (.notAName, 1): self = .notAName(names[0], in: world)
        case (.isA, 1):
            guard let kind = EntityKind.allCases.first(where: { $0.finding.name == decision.answer }) else { return nil }
            self = .kind(names[0], kind, in: world)
        case (.inside, 2): self = .inside(names[0], names[1], in: world)
        case (.notInside, 2): self = .notInside(names[0], names[1], in: world)
        default: return nil
        }
    }
}
