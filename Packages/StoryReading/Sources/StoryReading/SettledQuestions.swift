import Foundation
import ProjectModel
import StoryFacts
import StoryMemory

/// What a question asks, in a form that stays the same when the reading, the identities and the words around it change.
struct AskedQuestion {
    /// The kind of decision that would settle it.
    var kind: Decision.Kind
    var world: WorldID?
    /// Whom it is about by name. Empty for a question about single words.
    var who: [ItemID] = []
    var names: [String] = []
    /// The words it is about. Empty for a question about names, which are asked about wherever they are written.
    var passages: [Passage] = []
    /// What two people are asked to be to each other.
    var tie: Tie?
    /// What was concluded from each of them, or nothing if it is about the words themselves.
    var conclusions: [ExactString] = []

    init(_ question: BookQuestion, _ record: StoryRecord) {
        switch question.subject {
        case .who(let asked):
            world = asked.world
            switch asked.subject {
            case .same(let one, let two):
                if let implied = [one, two].compactMap(record.entity).first(where: { !$0.isNamed }) {
                    (kind, who, passages) = (.mention, [implied.id == one ? two : one], implied.mentions.map(\.passage))
                } else {
                    (kind, who) = (.sameThing, [one, two])
                }
            // Asked about the one, whoever the others are.
            case .which(let one, _): (kind, who) = (.sameThing, [one])
            case .kind(let one): (kind, who) = (.isA, [one])
            case .shared(let one, _): (kind, who) = (.onlyOne, [one])
            // About this one place, like "her father".
            case .meant(let one, _): (kind, who, passages) = (.mention, [one], asked.evidence)
            case .inside(let inner, let outer): (kind, who) = (.inside, [inner, outer])
            }
            names = who.map { record.entity($0)?.label ?? "" }
        case .whose(let fact): (kind, passages) = (.fact, [fact.words])
        case .family(let tie):
            (kind, world, who, self.tie) = (.related, tie.world, [tie.one, tie.two], tie)
            names = who.map { record.entity($0)?.label ?? "" }
        case .twoFacts(let pair):
            conclusions = .init(of: pair.first.conclusion, pair.second.conclusion)
            (kind, passages) = (conclusions.isEmpty ? .stillFits : .concludedStillFits, [pair.first.words, pair.second.words])
        case .dates(let mismatch): (kind, passages) = (.stillFits, mismatch.passages)
        case .countedFrom(let distance): (kind, passages) = (.countedFrom, [distance.passage])
        }
    }
}

/// Which questions the author has dealt with. The one rule for "never ask the same thing twice", described in
/// docs/READING.md. Where it is in doubt, a question is not asked.
struct SettledQuestions {
    /// Words an answer was about, and what became of them.
    private struct Words {
        var passage: Passage
        var stillReads: Bool
        /// The paragraph after it, where the second half is after a split.
        var next: BlockID?

        /// Whether a question about these other words is about the same ones, neither changed nor written over.
        func isUnchanged(as asked: Passage) -> Bool {
            if passage.block == asked.block { return stillReads ? passage.range.overlaps(asked.range) : passage.quote == asked.quote }
            // Split in the middle, the answer stayed with the first half.
            return !stillReads && next == asked.block && passage.quote.string.contains(asked.quote.string)
        }
    }

    private struct Settled {
        var decision: Decision
        var kind: Decision.Kind
        var words: [Words]
        var who: ItemID?
        var family: FamilyAnswer?
    }

    private let settled: [Settled]
    private let record: StoryRecord

    init(_ project: Project, _ record: StoryRecord) {
        self.record = record
        settled = project.decisions.compactMap { decision in
            guard let kind = Self.question(answeredBy: decision) else { return nil }
            let words = decision.passages.map { passage in
                let stillReads = project.stillReads(passage)
                return Words(passage: passage, stillReads: stillReads, next: stillReads ? nil : project.block(after: passage.block))
            }
            return Settled(decision: decision, kind: kind, words: words, who: record.meant(by: decision, in: project), family: FamilyAnswer(decision, record, project))
        }
    }

    /// The kind that stands for a question in `AskedQuestion`. Nil for decisions that answer none.
    private static func question(answeredBy decision: Decision) -> Decision.Kind? {
        switch decision.kind {
        case .sameThing, .differentThings: .sameThing
        case .isA, .notAName: .isA
        case .onlyOne: .onlyOne
        case .inside, .notInside: .inside
        case .related, .notRelated: .related
        case .mention, .notAbout: .mention
        case .fact, .misread: .fact
        case .stillFits, .concludedStillFits: decision.kind
        case .countedFrom, .notADate: .countedFrom
        case .later, .neverAsk: Decision.Kind(name: decision.answer)
        default: nil
        }
    }

    /// The questions that may still be asked, now or some other day.
    func left(of questions: [BookQuestion]) -> [BookQuestion] {
        questions.filter { question in
            let asked = AskedQuestion(question, record)
            return !settled.contains { $0.decision.comesBack == nil && isAbout($0, asked) }
        }
    }

    /// The last decision that put each question off.
    func putOff(among questions: [BookQuestion]) -> [BookQuestion.ID: DecisionID] {
        let later = settled.filter { $0.decision.comesBack != nil }
        guard !later.isEmpty else { return [:] }
        return questions.reduce(into: [:]) { result, question in
            let asked = AskedQuestion(question, record)
            result[question.id] = later.last { isAbout($0, asked) }?.decision.id
        }
    }

    /// The fact without those the author said it isn't about. Nil if nobody is left.
    func withoutRefused(_ fact: Fact) -> Fact? {
        var fact = fact
        fact.candidates.removeAll { who in
            settled.contains { $0.decision.kind == .notAbout && $0.who == who.item && who.item != nil && covers($0.words, fact.words) }
        }
        return fact.candidates.isEmpty ? nil : fact
    }

    /// "Which of these?" without those the author said it isn't. Nil if nobody is left.
    func withoutRefused(_ question: MemoryQuestion) -> MemoryQuestion? {
        guard case .which(let one, let options) = question.subject else { return question }
        let left = options.filter { option in
            !settled.contains { settled in
                settled.kind == .sameThing && settled.decision.comesBack == nil
                    && ([[one, option], [option, one]].contains { isCalled($0, settled.decision.names, question.world, settled) })
            }
        }
        if left.count == options.count { return question }
        guard let first = left.first else { return nil }
        return MemoryQuestion(left.count == 1 ? .same(one, first) : .which(one, left), in: question.world, question.reasons, evidence: question.evidence)
    }

    private func isAbout(_ one: Settled, _ asked: AskedQuestion) -> Bool {
        // What is no date can't fail to match one either.
        if one.decision.kind == .notADate, asked.kind == .stillFits { return asked.passages.contains { covers(one.words, $0) } }
        guard one.kind == asked.kind, Set(one.decision.concluded) == Set(asked.conclusions.map { Conclusion($0.string) }) else { return false }
        let isAboutTwo = [.stillFits, .concludedStillFits].contains(asked.kind)
        // "Don't ask this" holds for these words, whoever they are about. With other words it is another question.
        if one.decision.kind == .neverAsk, !asked.passages.isEmpty {
            let isSame = { passage in one.words.contains { $0.isUnchanged(as: passage) } }
            return isAboutTwo ? one.words.count == asked.passages.count && asked.passages.allSatisfy(isSame) : asked.passages.contains(where: isSame)
        }
        switch asked.kind {
        case .mention:
            // Whoever they are, the author has said it. A no speaks only of the one who was asked about.
            let isThem = one.decision.kind == .mention || one.who == asked.who.first || isCalled(asked.who, one.decision.names, asked.world, one)
            return isThem && asked.passages.contains { covers(one.words, $0) }
        case .stillFits, .concludedStillFits:
            return one.words.count == asked.passages.count && asked.passages.allSatisfy { covers(one.words, $0) }
        case .fact, .countedFrom:
            return one.words.first.map { covers([$0], asked.passages[0]) } ?? false
        case .sameThing:
            // "Don't ask who Miss Bennet is" holds also when only one is left whom she may be.
            if one.decision.kind == .neverAsk, one.decision.names.count == 1, let first = asked.who.first, isCalled([first], one.decision.names, asked.world, one) { return true }
            return isCalled(asked.who, one.decision.names, asked.world, one) || isCalled(asked.who, one.decision.names.reversed(), asked.world, one)
        case .related:
            if let family = one.family, let tie = asked.tie { return family.settles(tie) }
            // "Don't ask this" holds whatever they are asked to be to each other.
            guard [.neverAsk, .later].contains(one.decision.kind) else { return false }
            return isCalled(asked.who, one.decision.names, asked.world, one) || isCalled(asked.who, one.decision.names.reversed(), asked.world, one)
        default:
            return isCalled(asked.who, one.decision.names, asked.world, one)
        }
    }

    /// Whether these people and places, in this order, have these among their names.
    private func isCalled(_ who: [ItemID], _ names: [ExactString], _ world: WorldID?, _ one: Settled) -> Bool {
        !names.isEmpty && who.count == names.count && one.decision.world == world && zip(who, names).allSatisfy { id, name in
            record.entity(id)?.names.contains { $0.text == name.string } ?? false
        }
    }

    // MARK: Words

    private func covers(_ settled: [Words], _ asked: Passage) -> Bool { settled.contains { covers($0, asked) } }

    /// Whether a question about these words is the one that was settled.
    private func covers(_ words: Words, _ asked: Passage) -> Bool {
        let passage = words.passage
        guard passage.block == asked.block else {
            // Split in the middle: the answer stayed with the first half.
            return !words.stillReads && words.next == asked.block && passage.quote.string.contains(asked.quote.string)
        }
        // As long as a letter is left, the place is known, whatever the words have become.
        if !passage.range.isEmpty { return passage.range.overlaps(asked.range) }
        // All of them were replaced or retyped, by something in the same place or by much the same words.
        let place = passage.range.lowerBound
        return asked.range.lowerBound <= place && place <= asked.range.upperBound || Self.areAlike(passage.quote.string, asked.quote.string)
    }

    /// Whether at least half of the shorter one's words are in the other.
    private static func areAlike(_ one: String, _ two: String) -> Bool {
        func words(_ text: String) -> Set<String> {
            var result: Set<String> = []
            text.enumerateSubstrings(in: text.startIndex..., options: .byWords) { word, _, _, _ in
                if let word { result.insert(word.lowercased()) }
            }
            return result
        }
        let one = words(one), two = words(two)
        return !one.isEmpty && !two.isEmpty && one.intersection(two).count * 2 >= min(one.count, two.count)
    }
}

extension Project {
    fileprivate func block(after id: BlockID) -> BlockID? {
        for section in sections.values {
            let blocks = section.blocks
            if let index = blocks.firstIndex(where: { $0.id == id }) { return index + 1 < blocks.count ? blocks[index + 1].id : nil }
        }
        return nil
    }
}
