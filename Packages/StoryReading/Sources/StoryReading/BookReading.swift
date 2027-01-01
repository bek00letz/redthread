import LanguageModels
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
    /// Which parts of it are told by "I", and by whom.
    public var narration: Narration { facts.narration }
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

    private let everyScene: [StoryScene]
    /// Every scene that tells of something, as the book tells them, and those without a place in it at the end.
    public func scenes() -> [StoryScene] { everyScene }

    /// The decision that put a question off, whether or not its day has come.
    let putOff: [BookQuestion.ID: DecisionID]
    /// Which identity those have now who were found to be somebody else.
    var successors: [ItemID: ItemID]
    /// The section of every paragraph, also of those in footnotes and captions.
    let homes: [BlockID: SectionID]

    /// Whether a model has read all of it.
    public var isComplete: Bool { gaps.isEmpty && facts.open.isEmpty && facts.openTies.isEmpty && facts.openFacts.isEmpty }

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
    /// Who is what to whom, as far as it can be shown: what the author said, and what the book says in plain words or by the very
    /// name, like "Mrs. John Vance", unless the author says otherwise. Each with every place that says it.
    public let ties: [Tie]

    /// What somebody has to do with whom.
    public func family(of id: ItemID) -> [(id: ItemID, relative: Relative, tie: Tie)] {
        let id = current(id)
        return ties.filter { $0.both.contains(id) }.map { tie in
            let other = tie.one == id ? tie.two : tie.one
            return (other, facts.relative(other, of: id, in: tie), tie)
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
        _ project: Project, memory: Reading, time: TimeReading, timeline: Timeline, facts: FactReading, setAside: [String: ModelProblem],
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
        everyScene = StoryScene.all(project, record, timeline, facts)
        let said = project.familyAnswers(record), yes = said.filter(\.isTrue)
        ties = [Tie].joined(yes.map(\.tie) + facts.ties.filter { tie in
            // A model's words stand under what the author said yes to.
            yes.contains { $0.tie.isSame(as: tie) } || tie.isShown && !said.contains { $0.settles(tie) }
        }) { position[$0.block] ?? .max }
        // What the author said of either side settles a contradiction.
        let pairs = facts.pairs.filter { pair in !facts.ties(in: pair).contains { tie in said.contains { $0.settles(tie) } } }
        let all = BookQuestion.askingWhoFirst(
            BookQuestion.all(record, facts.questions.compactMap(settled.withoutRefused), facts.ties.filter { !$0.isShown }, pairs, timeline), record, settled.left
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
