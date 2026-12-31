import ProjectModel
import StoryFacts
import StoryMemory
import StoryTime

/// Everything known about a book, all of it from one state of the text.
///
/// It never changes. The next reading is another value, so a screen that keeps to one never shows a mix of two. So is the
/// same reading once somebody got a new name (`NewNames`).
public struct BookReading: Sendable {
    /// Paragraphs the model hasn't read as they are now.
    public struct Gap: Hashable, Sendable {
        public enum Reason: Hashable, Sendable {
            /// It is still to come. `BookReading.model` says if there is something in the way.
            case notYet
            /// The model would not read it, or its answer made no sense. It is not asked again until the words change.
            case refused
            case unknownLanguage(LanguageTag)
        }

        public var section: SectionID
        public var blocks: [BlockID]
        public var reason: Reason
    }

    /// The project as it was read.
    public let project: Project
    /// People and places, what is inside what, and nothing the author hasn't confirmed as more than likely.
    public internal(set) var record: StoryRecord
    /// Dates and ages, and where they are in time.
    public let timeline: Timeline
    /// What the book says about people and places.
    public let facts: FactReading
    /// Everything only the author can settle, in reading order, without what they never want to be asked.
    /// `BookReader.questions` also leaves out what was just answered or put off.
    public let questions: [BookQuestion]
    /// People and places in an order that stays: who was there keeps their place, and new ones come in where the story has them.
    public let order: [ItemID]
    /// What the model hasn't read.
    public let gaps: [Gap]
    /// Languages the rules for facts or dates don't know. Nothing was looked for in them.
    public let unknownLanguages: Set<LanguageTag>
    /// Answers whose words are gone from the text, or whoever they were about. `BookReader.lostAnswers` leaves out what was settled since.
    public let lostAnswers: [LostAnswer]
    /// The names in the book, as they can be spelled. Worked out with the reading, so looking a word up costs nothing.
    public let spellings: Set<String>
    public internal(set) var model: ModelState

    /// The decision that put a question off, whether or not its day has come.
    let putOff: [BookQuestion.ID: DecisionID]
    /// Which identity those have now who were found to be somebody else.
    var successors: [ItemID: ItemID]
    /// Who is whose family. An answer goes by names, and somebody can have another one before the next reading.
    var families: [(one: ItemID, two: ItemID, answer: FamilyAnswer)]
    /// The section of every paragraph, also of those in footnotes and captions.
    let homes: [BlockID: SectionID]

    /// Whether a model has read all of it.
    public var isComplete: Bool { gaps.isEmpty && facts.open.isEmpty }

    /// Who an identity means in this reading. A card keeps the one it was opened with, also when two turned out to be one.
    public func current(_ id: ItemID) -> ItemID {
        var id = project.item(id)?.id ?? id
        var steps = 0
        while let next = successors[id], steps < successors.count {
            id = next
            steps += 1
        }
        return id
    }

    public func entity(_ id: ItemID) -> StoryEntity? { record.entity(current(id)) }
    /// Whom the author said to be family of somebody, or who is by name like "Mrs. John Vance", and what they are to them.
    public func family(of id: ItemID) -> [(id: ItemID, relative: Relative, answer: FamilyAnswer)] {
        let id = current(id)
        return families.filter { [$0.one, $0.two].contains(id) }.map { tie in
            let other = tie.one == id ? tie.two : tie.one
            return (other, facts.relative(other, of: id, tie.answer.relation, isParent: other == tie.one), tie.answer)
        }
    }
    public func facts(about id: ItemID) -> [Fact] { facts.facts(about: .item(current(id))) }
    /// The section words were in when they were read, also those of a footnote or a caption.
    public func section(of passage: Passage) -> SectionID? { homes[passage.block] }
    /// Everything to ask on one card.
    public func questions(about id: ItemID) -> [BookQuestion] { questions.filter { $0.about.contains(current(id)) } }
}

extension BookReading {
    /// - Parameter previous: what is shown now. Identities and order go on from there.
    init(
        _ project: Project, memory: Reading, time: TimeReading, timeline: Timeline, facts: FactReading, setAside: [String: SuggesterProblem],
        model: ModelState, after previous: BookReading?
    ) {
        self.project = project
        var record = memory.record
        // The memory goes by the names alone. The facts know more about whom they may mean.
        let settled = SettledQuestions(project, record)
        record.questions = facts.whoIsWho.compactMap(settled.withoutRefused)
        self.record = record
        spellings = memory.record.spellings
        self.timeline = timeline
        self.facts = facts
        families = Self.families(project, record, facts)
        self.model = model
        gaps = memory.open.map { open in
            let reason: Gap.Reason = switch setAside[open.id] {
            case nil: .notYet
            case .unsupportedLanguage: .unknownLanguage(open.request.language)
            default: .refused
            }
            return Gap(section: open.section, blocks: open.blocks, reason: reason)
        }
        unknownLanguages = facts.report.unknownLanguages.union(time.unknownLanguages)

        var homes: [BlockID: SectionID] = [:], position: [BlockID: Int] = [:]
        for id in project.outline.all {
            for block in project.sections[id]?.everyBlock ?? [] {
                position[block.id] = homes.count
                homes[block.id] = id
            }
        }
        self.homes = homes
        let all = BookQuestion.askingWhoFirst(
            BookQuestion.all(record, facts.questions.compactMap(settled.withoutRefused), facts.likelyTies, facts.pairs, timeline), record, settled.left
        )
        putOff = settled.putOff(among: all)
        questions = all.enumerated().sorted { one, two in
            func place(_ question: BookQuestion) -> (Int, Int) {
                question.passages.first.map { (position[$0.block] ?? .max, $0.range.lowerBound) } ?? (.max, 0)
            }
            return (place(one.element).0, place(one.element).1, one.offset) < (place(two.element).0, place(two.element).1, two.offset)
        }.map(\.element)
        lostAnswers = project.lostAnswers(
            memory.record, memory.report, facts.report, timeline, homes: homes, isStillReading: model == .ready && gaps.contains { $0.reason == .notYet }
        )

        let known = Set(record.entities.map(\.id))
        var successors = previous?.successors ?? [:]
        for old in previous?.record.entities ?? [] where !known.contains(old.id) {
            // Whoever has the name now, if that is one and no more.
            let heirs = record.entities(named: old.label, in: old.world)
            if heirs.count == 1 { successors[old.id] = heirs[0].id }
        }
        // Somebody who is back is themselves again.
        self.successors = successors.filter { !known.contains($0.key) }

        var order = (previous?.order ?? []).filter(known.contains)
        var placed = Set(order), before: ItemID?
        for entity in record.entities {
            if placed.insert(entity.id).inserted {
                let index = before.flatMap(order.firstIndex).map { $0 + 1 } ?? 0
                order.insert(entity.id, at: index)
            }
            before = entity.id
        }
        self.order = order
    }

    private static func families(_ project: Project, _ record: StoryRecord, _ facts: FactReading) -> [(one: ItemID, two: ItemID, answer: FamilyAnswer)] {
        let said = project.decisions.compactMap(FamilyAnswer.init)
        let byName = facts.marriages.compactMap { tie -> FamilyAnswer? in
            guard let one = record.entity(tie.one)?.label, let two = record.entity(tie.two)?.label,
                  // The author's word counts, whatever they said the two are.
                  !said.contains(where: { $0.world == tie.world && Set([$0.one, $0.two]) == [one, two] }) else { return nil }
            return FamilyAnswer(one, two, tie.relation, in: tie.world, isTrue: true)
        }
        return (said + byName).filter(\.isTrue).compactMap { answer in
            func who(_ name: String) -> ItemID? {
                let all = record.entities(named: name, in: answer.world), exact = all.filter { $0.label == name }
                return all.count == 1 ? all[0].id : exact.count == 1 ? exact[0].id : nil
            }
            guard let one = who(answer.one), let two = who(answer.two), one != two else { return nil }
            return (one, two, answer)
        }
    }
}

extension ProjectSection {
    /// Every paragraph, with those in footnotes and captions after the one that holds them.
    var everyBlock: [TextBlock] { blocks.flatMap(\.withInner) }
}

extension TextBlock {
    fileprivate var withInner: [TextBlock] {
        [self] + inlines.flatMap { inline in
            switch inline {
            case .footnote(let footnote): footnote.content.flatMap(\.withInner)
            case .picture(let picture): picture.caption.flatMap(\.withInner)
            case .text, .unknown: [TextBlock]()
            }
        }
    }
}
