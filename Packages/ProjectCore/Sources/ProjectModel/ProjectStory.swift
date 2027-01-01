import Foundation

// MARK: - Worlds

extension Project {
    /// The story world a section belongs to: its own, or that of the part it is in, or the project's first.
    public func world(of id: SectionID) -> WorldID {
        var current: SectionID? = id
        while let section = current {
            if let world = sections[section]?.header.world { return world }
            current = outline.parent(of: section)
        }
        return worlds[0].id
    }

    /// The story world of a paragraph, also of one in a footnote or caption.
    public func world(ofBlock id: BlockID) -> WorldID {
        sections.values.first { $0.blocks.contains { $0.paragraph(id) != nil } }.map { world(of: $0.id) } ?? worlds[0].id
    }

    @discardableResult
    public mutating func addWorld(name: ExactString, ids: inout IdentityMaker) -> WorldID {
        let world = World(id: ids.make(), name: name)
        worlds.append(world)
        return world.id
    }
}

// MARK: - People, places and other items

extension Project {
    @discardableResult
    public mutating func addItem(
        _ name: ExactString, foundAs finding: Finding? = nil, in world: WorldID? = nil, ids: inout IdentityMaker
    ) -> ItemID {
        let id: ItemID = ids.make()
        append(id, name, finding, world)
        return id
    }

    /// Adds an item under an identity the caller already uses for it, such as someone the memory found.
    /// Refused if anything in the project has that identity, even an item that was joined to another.
    public mutating func addItem(
        _ name: ExactString, id: ItemID, foundAs finding: Finding? = nil, in world: WorldID? = nil
    ) throws {
        guard !collectIdentities().contains(id.uuid) else { throw EditError.identityInUse }
        append(id, name, finding, world)
    }

    private mutating func append(_ id: ItemID, _ name: ExactString, _ finding: Finding?, _ world: WorldID?) {
        let known = world.flatMap { world in worlds.first { $0.id == world }?.id }
        items.append(StoryItem(id: id, world: known ?? worlds[0].id, name: name, foundAs: finding))
    }

    /// The item a link leads to, even if it was since said to be the same as another.
    public func item(_ id: ItemID) -> StoryItem? {
        items.first { $0.id == id } ?? items.first { $0.allIDs.contains(id) }
    }

    /// Changes an item's names, note or what the reading found it to be.
    public mutating func updateItem(_ id: ItemID, _ change: (inout StoryItem) -> Void) throws {
        guard let current = item(id), let index = items.firstIndex(where: { $0.id == current.id }) else {
            throw EditError.noSuchItem
        }
        change(&items[index])
        items[index].id = current.id
    }

    public mutating func setContainer(_ id: ItemID, within container: ItemID?) throws {
        guard let current = item(id), let index = items.firstIndex(where: { $0.id == current.id }) else {
            throw EditError.noSuchItem
        }
        if let container {
            guard let place = item(container) else { throw EditError.noSuchItem }
            guard place.world == current.world else { throw EditError.differentWorlds }
        }
        items[index].within = container
        if hasContainerLoop(current.id) {
            items[index].within = current.within
            throw EditError.wouldContainItself
        }
    }

    package func hasContainerLoop(_ id: ItemID) -> Bool {
        var visited: Set<ItemID> = []
        var current = item(id)
        while let item = current {
            guard visited.insert(item.id).inserted else { return true }
            current = item.within.flatMap { self.item($0) }
        }
        return false
    }

    /// The author said two items are the same. The second becomes part of the first, with all it held.
    public mutating func joinItems(_ kept: ItemID, _ other: ItemID) throws {
        guard let first = item(kept), let second = item(other), first.id != second.id else {
            throw EditError.noSuchItem
        }
        guard first.world == second.world else { throw EditError.differentWorlds }
        items.removeAll { $0.id == second.id }
        guard let index = items.firstIndex(where: { $0.id == first.id }) else { throw EditError.noSuchItem }
        items[index].absorbed.append(second)
        if hasContainerLoop(first.id) { items[index].within = nil }
        if items[index].within == nil, let outer = second.within {
            items[index].within = outer
            if hasContainerLoop(first.id) { items[index].within = nil }
        }
    }

    /// The author said that two who were joined are not the same after all. The one that became part of another is itself again,
    /// with all it held, and links to it lead to it.
    public mutating func partItem(_ id: ItemID) throws {
        for index in items.indices {
            guard let found = items[index].takeOut(id) else { continue }
            items.append(found)
            if hasContainerLoop(id) { items[items.count - 1].within = nil }
            return
        }
        throw EditError.noSuchItem
    }

    @discardableResult
    public mutating func addDecision(
        _ kind: Decision.Kind, about subjects: [Subject] = [], passages: [Passage] = [],
        answer: ExactString = "", names: [ExactString] = [], in world: WorldID? = nil, comesBack: CalendarDay? = nil,
        isReal: Bool = false, conclusions: [ExactString] = [], ids: inout IdentityMaker
    ) -> DecisionID {
        let decision = Decision(
            id: ids.make(), kind: kind, subjects: subjects, passages: passages, answer: answer,
            names: names, world: world, comesBack: comesBack, isReal: isReal, conclusions: conclusions
        )
        decisions.append(decision)
        return decision.id
    }

    /// Takes a decision back, because the author did or because a later one replaces it.
    public mutating func removeDecision(_ id: DecisionID) {
        decisions.removeAll { $0.id == id }
    }

    /// Changes what a decision says without making it another, for example when a birth moves along with the story.
    public mutating func setAnswer(_ answer: ExactString, of id: DecisionID) {
        for index in decisions.indices where decisions[index].id == id { decisions[index].answer = answer }
    }

    /// A passage for the words now at a range inside one paragraph, also one in a footnote or caption.
    public func passage(in block: BlockID, _ range: Range<Int>) -> Passage? {
        sections.values.lazy.compactMap { $0.passage(in: block, range) }.first
    }

    /// Whether the words a decision was about are still there, unchanged.
    public func stillReads(_ passage: Passage) -> Bool {
        self.passage(in: passage.block, passage.range)?.quote == passage.quote
    }
}

extension ProjectSection {
    /// The same for whoever knows which section it is in. Nil if it isn't there.
    public func passage(in block: BlockID, _ range: Range<Int>) -> Passage? {
        guard let found = blocks.lazy.compactMap({ $0.paragraph(block) }).first else { return nil }
        let low = found.aligned(min(range.lowerBound, found.length)), high = max(low, found.aligned(min(range.upperBound, found.length)))
        return Passage(block: block, range: low..<high, quote: found.words(low..<high))
    }

    /// The scene a paragraph is in, also one in a footnote or caption, or the section itself for what comes before the first.
    public func owner(of block: BlockID) -> NoteOwner {
        scenes.first { $0.blocks.contains { $0.paragraph(block) != nil } }.map { .scene($0.id) } ?? .section(id)
    }
}

extension TextBlock {
    package func words(_ range: Range<Int>) -> ExactString {
        ExactString(TextBlock(header: header, inlines: slice(range)).plainText)
    }
}

// MARK: - Kinds

extension Project {
    /// The kind with this identity, or the one that took its place when it was removed.
    public func kind(_ id: KindID) -> CardKind? {
        kinds.first { $0.id == id } ?? kinds.first { $0.replaces.contains(id) }
    }

    /// The kind of anything that can stand on the board.
    ///
    /// The author's choice comes first. Without one, `finding` (what the latest reading says) decides,
    /// or what the reading last said if there is no newer one. Nil only when no rule covers the finding.
    public func kind(of subject: Subject, finding: Finding? = nil) -> CardKind? {
        let item = subject.form == .item ? item(ItemID(subject.uuid)) : nil
        let identities = item.map { [$0.id.uuid] + $0.allIDs.map(\.uuid) } ?? [subject.uuid]
        for uuid in identities {
            if let assignment = kindAssignments.first(where: { $0.subject == Subject(form: subject.form, uuid: uuid) }),
               let kind = kind(assignment.kind) {
                return kind
            }
        }
        guard let found = finding ?? item?.foundAs else { return nil }
        return findingRules.first { $0.finding == found }.flatMap { kind($0.kind) }
    }

    @discardableResult
    public mutating func addKind(
        name: ExactString, icon: IconName, color: KindColor, ids: inout IdentityMaker
    ) -> KindID {
        let kind = CardKind(id: ids.make(), name: name, icon: icon, color: color)
        kinds.append(kind)
        return kind.id
    }

    /// Changes a kind's name, icon or colour, for every card of that kind at once.
    public mutating func updateKind(_ id: KindID, _ change: (inout CardKind) -> Void) throws {
        guard let current = kind(id), let index = kinds.firstIndex(where: { $0.id == current.id }) else {
            throw EditError.noSuchKind
        }
        change(&kinds[index])
        kinds[index].id = current.id
    }

    /// Removes a kind. Everything that used it becomes the replacement, and nothing else changes.
    public mutating func removeKind(_ id: KindID, replacement: KindID) throws {
        guard let removed = kinds.first(where: { $0.id == id }) else { throw EditError.noSuchKind }
        guard let target = kind(replacement) else { throw EditError.noSuchKind }
        guard target.id != id else { throw EditError.replacementNeeded }
        for index in kindAssignments.indices where kind(kindAssignments[index].kind)?.id == id {
            kindAssignments[index].kind = target.id
        }
        for index in findingRules.indices where kind(findingRules[index].kind)?.id == id {
            findingRules[index].kind = target.id
        }
        kinds.removeAll { $0.id == id }
        // Data this version does not understand may still name the old kind, so it keeps leading somewhere.
        for index in kinds.indices where kinds[index].id == target.id {
            kinds[index].replaces += [id] + removed.replaces
        }
    }

    /// The author's own choice of kind for one card.
    public mutating func assignKind(_ id: KindID, to subject: Subject) throws {
        guard let kind = kind(id) else { throw EditError.noSuchKind }
        let subject = canonical(subject)
        if let index = kindAssignments.firstIndex(where: { $0.subject == subject }) {
            kindAssignments[index].kind = kind.id
        } else {
            kindAssignments.append(KindAssignment(subject: subject, kind: kind.id))
        }
    }

    /// Goes back to what the reading says.
    public mutating func clearKind(of subject: Subject) {
        let subjects: Set<Subject>
        if subject.form == .item, let item = item(ItemID(subject.uuid)) {
            subjects = Set(item.allIDs.map(Subject.item))
        } else {
            subjects = [subject]
        }
        kindAssignments.removeAll { subjects.contains($0.subject) }
    }

    /// Which finding gets which kind when the author has not chosen.
    public mutating func setRule(for finding: Finding, kind id: KindID) throws {
        guard let kind = kind(id) else { throw EditError.noSuchKind }
        if let index = findingRules.firstIndex(where: { $0.finding == finding }) {
            findingRules[index].kind = kind.id
        } else {
            findingRules.append(FindingRule(finding: finding, kind: kind.id))
        }
    }

    private func canonical(_ subject: Subject) -> Subject {
        guard subject.form == .item, let item = item(ItemID(subject.uuid)) else { return subject }
        return .item(item.id)
    }
}

// MARK: - Undo

/// Undo keeps the project as it was, not instructions for getting back.
/// Every identity, note and decision therefore returns exactly.
public struct ProjectHistory: Sendable {
    /// A selection in one section, so undo can show the author what it changed.
    public struct Place: Hashable, Sendable {
        public var section: SectionID
        public var range: Range<Int>

        public init(section: SectionID, range: Range<Int>) {
            self.section = section
            self.range = range
        }
    }

    public struct Step: Identifiable, Sendable {
        /// Stays the same when the step is undone and redone, so it can be told whether it is still the latest.
        public let id: UUID
        public let name: String
        /// Where the author was before the change.
        public let before: Place?
        /// Where the change left them. It moves along while more is added to the same step.
        public package(set) var after: Place?
        /// The words this step counted for in the writing history. Nil if it was not writing.
        public package(set) var written: WrittenWords?
        package let project: Project

        /// Whether undoing this step from that project changes nothing.
        public func changesNothing(in other: Project) -> Bool {
            var project = project
            project.keepBoardPlace(of: other)
            return project == other
        }
    }

    public private(set) var past: [Step] = []
    public private(set) var future: [Step] = []
    public let limit: Int

    public init(limit: Int = 500) {
        self.limit = max(1, limit)
    }

    /// Call with the project as it was before a change. A change to many places is one step.
    public mutating func record(_ name: String, before project: Project, at place: Place? = nil, after: Place? = nil) {
        past.append(Step(id: UUID(), name: name, before: place, after: after, project: project))
        if past.count > limit { past.removeFirst(past.count - limit) }
        future.removeAll()
    }

    /// Adds a change to the latest step instead of making a new one, such as the next letter of a word.
    public mutating func extendLatest(after place: Place?) {
        guard !past.isEmpty else { return }
        past[past.count - 1].after = place
        future.removeAll()
    }

    /// Drops the latest step, when what was added to it has undone it.
    public mutating func forgetLatest() {
        if !past.isEmpty { past.removeLast() }
    }

    /// Something of the project that could not be read before is there now, such as a chapter that had not arrived.
    /// It was part of the book all along, so every earlier and later state gets it too. Otherwise an undo would take
    /// it out again, and the next save would delete it.
    public mutating func takeIn(_ change: (inout Project) -> Void) {
        func changed(_ step: Step) -> Step {
            var project = step.project
            change(&project)
            return step.holding(project)
        }
        past = past.map(changed)
        future = future.map(changed)
    }

    /// Counts the latest step as writing. Call it after `record`, and again after every `extendLatest`:
    /// the whole step is counted afresh, so a slip corrected at once never shows.
    public mutating func countLatest(in writing: inout WritingHistory, now project: Project, on day: CalendarDay) {
        guard let step = past.last else { return }
        countLatest(WrittenWords(from: step.project, to: project, on: step.written?.day ?? day), in: &writing)
    }

    /// Counts the latest step for words that are known already.
    public mutating func countLatest(_ words: WrittenWords, in writing: inout WritingHistory) {
        guard let step = past.last else { return }
        if let earlier = step.written { writing.takeBack(earlier) }
        writing.count(words)
        past[past.count - 1].written = words
    }

    public mutating func undo(_ project: inout Project) -> Bool {
        var unused = WritingHistory()
        return undo(&project, writing: &unused)
    }

    public mutating func redo(_ project: inout Project) -> Bool {
        var unused = WritingHistory()
        return redo(&project, writing: &unused)
    }

    /// Goes back one step. If it was writing, it is taken off the day it was counted on. Everything else in the
    /// writing history stays, whatever the project was like before.
    public mutating func undo(_ project: inout Project, writing: inout WritingHistory) -> Bool {
        guard let step = past.popLast() else { return false }
        if let written = step.written { writing.takeBack(written) }
        future.append(step.holding(project))
        let current = project
        project = step.project
        project.keepBoardPlace(of: current)
        return true
    }

    /// Goes forward again. Writing counts again, on its own day.
    public mutating func redo(_ project: inout Project, writing: inout WritingHistory) -> Bool {
        guard let step = future.popLast() else { return false }
        if let written = step.written { writing.count(written) }
        past.append(step.holding(project))
        let current = project
        project = step.project
        project.keepBoardPlace(of: current)
        return true
    }
}

extension ProjectHistory.Step {
    fileprivate func holding(_ project: Project) -> ProjectHistory.Step {
        ProjectHistory.Step(id: id, name: name, before: before, after: after, written: written, project: project)
    }
}
