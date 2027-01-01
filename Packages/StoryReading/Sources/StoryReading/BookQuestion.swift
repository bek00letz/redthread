import ProjectModel
import StoryFacts
import StoryMemory
import StoryTime

/// Something only the author can settle. Never an error, and nothing was assumed.
public struct BookQuestion: Hashable, Sendable, Identifiable {
    public enum Subject: Hashable, Sendable {
        /// Who is who, what is where, and what is a name.
        case who(MemoryQuestion)
        /// These words say something, but about whom?
        case whose(Fact)
        /// Each has a relative the other may be, or a model says that these words tie them. Do they?
        case family(Tie)
        /// Two facts that don't seem to fit.
        case twoFacts(Pair)
        /// Dates or ages that don't seem to match.
        case dates(Mismatch)
        /// A distance in time. Counted from where?
        case countedFrom(OpenDistance)
    }

    /// The same question has the same identity in the next reading.
    public let id: String
    public let subject: Subject
    /// The people and places on whose cards it belongs.
    public let about: [ItemID]
    /// The author's words it starts from. The first one is where it stands in the book.
    public let passages: [Passage]
    /// What can be answered. `notThisOne` is always among them.
    public let replies: [Reply]

    /// Whoever asks "who" may not have thought of the right one. So the answer to that can be anybody who fits, besides the replies.
    public func canMean(_ id: ItemID, in reading: BookReading) -> Bool {
        if replies.contains(.one(id)) { return true }
        switch subject {
        case .whose(let fact):
            guard let entity = reading.entity(id), entity.world == fact.world, case .known(let kind) = entity.kind else { return false }
            return KindRow.standard.contains { $0.kind == fact.kind && $0.about == kind }
        case .who(let asked):
            if case .which(let one, _) = asked.subject { return reading.canBeOne(one, id) }
            // Who else has this name is known.
            return false
        case .family, .twoFacts, .dates, .countedFrom: return false
        }
    }

    func takes(_ reply: Reply, in reading: BookReading) -> Bool {
        if case .one(let id) = reply { canMean(id, in: reading) } else { replies.contains(reply) }
    }
}

/// What the author says to a question.
public enum Reply: Hashable, Sendable {
    case yes, no
    /// This one of those it may be.
    case one(ItemID)
    /// Not this one. The others are still possible.
    case notOne(ItemID)
    case kind(EntityKind)
    /// This is no person and no place.
    case notAName
    /// Everyone called this is one.
    case onlyOne
    /// There are several. That alone says nothing about who is meant where, so it can't be kept: show `BookReader.separation(of:)`.
    case several
    /// These two don't match, and that's how it should be.
    case bothRight
    /// These words say nothing about anyone.
    case saysNothing
    /// Counted from these words.
    case from(Passage)
    /// These words are no date, no age and no distance in time.
    case notADate(Passage)
    /// Never this one again, for whatever reason, unless its words change.
    case notThisOne
}

extension BookQuestion {
    /// Two that don't match may be two people. Where anything speaks for that, it is asked first, and the two are shown as
    /// a contradiction only once the author has said that it is one person, or doesn't want to be asked.
    /// - Parameter left: the questions that are still open among some.
    static func askingWhoFirst(_ questions: [BookQuestion], _ record: StoryRecord, _ left: ([BookQuestion]) -> [BookQuestion]) -> [BookQuestion] {
        var asked = left(questions), first: [ItemID: BookQuestion] = [:]
        for question in asked {
            guard let who = question.clashAbout, first[who] == nil, let world = record.entity(who)?.world else { continue }
            let isAsked = asked.contains { if case .who(let one) = $0.subject, case .shared(who, _) = one.subject { true } else { false } }
            guard isAsked || record.hints[who] != nil else { continue }
            let isOne = BookQuestion(MemoryQuestion(isOne: who, or: record.signsOfSeveral(who).count, in: world, evidence: question.passages), record)
            if isAsked || !left([isOne]).isEmpty { first[who] = isOne }
        }
        guard !first.isEmpty else { return asked }
        asked.removeAll { question in question.clashAbout.map { first[$0] != nil } ?? first.values.contains { $0.id == question.id } }
        return asked + first.values.sorted { $0.id < $1.id }
    }

    /// Whom it is about, if two things said of them don't match.
    private var clashAbout: ItemID? {
        switch subject {
        case .twoFacts, .dates: about.first
        case .who, .whose, .family, .countedFrom: nil
        }
    }

    static func all(_ record: StoryRecord, _ facts: [Fact], _ ties: [Tie], _ pairs: [Pair], _ timeline: Timeline) -> [BookQuestion] {
        record.questions.map { BookQuestion($0, record) } + facts.map(BookQuestion.init) + ties.map(BookQuestion.init) + pairs.map(BookQuestion.init)
            + timeline.mismatches.map(BookQuestion.init) + timeline.openDistances.map { BookQuestion($0, timeline) }
    }

    private init(_ question: MemoryQuestion, _ record: StoryRecord) {
        func isNamed(_ id: ItemID) -> Bool { record.entity(id)?.isNamed ?? false }
        id = question.id
        subject = .who(question)
        passages = question.evidence
        switch question.subject {
        case .same(let one, let two):
            about = [one, two]
            replies = [.yes, .no] + [.notThisOne]
        case .which(let one, let options):
            about = [one] + options
            replies = options.map(Reply.one) + [.no] + [.notThisOne]
        case .kind(let one):
            about = [one]
            replies = [.kind(.person), .kind(.place), .notAName] + [.notThisOne]
        case .shared(let one, _):
            about = [one]
            replies = [.onlyOne, .several] + [.notThisOne]
        case .meant(let one, let people):
            about = [one] + people.filter { $0 != one }
            replies = people.map(Reply.one) + [.notThisOne]
        case .inside(let inner, let outer):
            about = [inner, outer]
            replies = [.yes, .no] + [.notThisOne]
        }
    }

    private init(_ fact: Fact) {
        id = "whose \(Self.name(fact.words)) \(fact.id.number)"
        subject = .whose(fact)
        about = fact.candidates.compactMap(\.item)
        passages = [fact.words, fact.sentence]
        replies = about.map(Reply.one) + about.map(Reply.notOne) + [.saysNothing] + [.notThisOne]
    }

    private init(_ tie: Tie) {
        let both = [tie.one, tie.two].map(\.description)
        id = "family \(tie.relation) \((tie.relation.isMutual ? both.sorted() : both).joined(separator: " "))"
        subject = .family(tie)
        about = [tie.one, tie.two]
        passages = tie.quotes
        replies = [.yes, .no] + [.notThisOne]
    }

    private init(_ pair: Pair) {
        id = "facts \(Self.name(pair.first)) \(Self.name(pair.second))"
        subject = .twoFacts(pair)
        about = pair.first.owner?.item.map { [$0] } ?? []
        passages = [pair.first.words, pair.second.words]
        replies = [.bothRight] + [.notThisOne]
    }

    private init(_ mismatch: Mismatch) {
        id = "dates \(mismatch.reason) \(mismatch.passages.map(Self.name).joined(separator: " "))"
        subject = .dates(mismatch)
        passages = mismatch.passages
        about = mismatch.reason == .age ? [mismatch.who?.item].compactMap { $0 } : []
        replies = [.bothRight] + mismatch.passages.map(Reply.notADate) + [.notThisOne]
    }

    private init(_ distance: OpenDistance, _ timeline: Timeline) {
        id = "from \(Self.name(distance.passage))"
        subject = .countedFrom(distance)
        about = []
        passages = [distance.passage]
        // A birth nobody wrote down has no words to count from.
        replies = distance.candidates.compactMap { timeline[$0]?.expression?.passage }.map(Reply.from) + [.notADate(distance.passage)] + [.notThisOne]
    }

    /// The paragraph and the words, not the position, which changes with every word before it.
    private static func name(_ passage: Passage) -> String { "\(passage.block) “\(passage.quote)”" }
    private static func name(_ fact: Fact) -> String { name(fact.words) + (fact.conclusion.map { " (\($0.key))" } ?? "") }
}

extension Who {
    /// The person or place, if it is one with a card.
    public var item: ItemID? { if case .item(let id) = self { id } else { nil } }
}
