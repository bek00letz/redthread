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
    /// What can be answered. `later` and `notThisOne` are always among them.
    public let replies: [Reply]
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
    /// Everyone called this is one. For two people with one name, see `BookReader.separate`.
    case onlyOne
    /// These two don't match, and that's how it should be.
    case bothRight
    /// These words say nothing about anyone.
    case saysNothing
    /// Counted from these words.
    case from(Passage)
    /// These words are no date, no age and no distance in time.
    case notADate(Passage)
    /// Not now. It is asked again after `BookReader.daysUntilLater`.
    case later
    /// Never this one again.
    case notThisOne
}

extension BookQuestion {
    static func all(_ record: StoryRecord, _ facts: [Fact], _ pairs: [Pair], _ timeline: Timeline) -> [BookQuestion] {
        record.questions.map { BookQuestion($0, record) } + facts.map(BookQuestion.init) + pairs.map(BookQuestion.init)
            + timeline.mismatches.map { BookQuestion($0, record) } + timeline.openDistances.map { BookQuestion($0, timeline) }
    }

    private static let always = [Reply.later, .notThisOne]

    private init(_ question: MemoryQuestion, _ record: StoryRecord) {
        func isNamed(_ id: ItemID) -> Bool { record.entity(id)?.isNamed ?? false }
        id = question.id
        subject = .who(question)
        passages = question.evidence
        switch question.subject {
        case .same(let one, let two):
            about = [one, two]
            replies = [.yes, .no] + Self.always
        case .which(let one, let options):
            about = [one] + options
            replies = options.map(Reply.one) + [.no] + Self.always
        case .kind(let one):
            about = [one]
            replies = [.kind(.person), .kind(.place), .notAName] + Self.always
        case .shared(let one):
            about = [one]
            replies = [.onlyOne] + Self.always
        case .inside(let inner, let outer):
            about = [inner, outer]
            replies = [.yes, .no] + Self.always
        }
    }

    private init(_ fact: Fact) {
        id = "whose \(Self.name(fact.words)) \(fact.id.number)"
        subject = .whose(fact)
        about = fact.candidates.compactMap(\.item)
        passages = [fact.words, fact.sentence]
        replies = about.map(Reply.one) + about.map(Reply.notOne) + [.saysNothing] + Self.always
    }

    private init(_ pair: Pair) {
        id = "facts \(Self.name(pair.first.words)) \(Self.name(pair.second.words))"
        subject = .twoFacts(pair)
        about = pair.first.owner?.item.map { [$0] } ?? []
        passages = [pair.first.words, pair.second.words]
        replies = [.bothRight] + Self.always
    }

    private init(_ mismatch: Mismatch, _ record: StoryRecord) {
        id = "dates \(mismatch.reason) \(mismatch.passages.map(Self.name).joined(separator: " "))"
        subject = .dates(mismatch)
        passages = mismatch.passages
        // Whoever is named in these words.
        about = mismatch.reason != .age ? [] : record.entities.filter { entity in
            entity.mentions.contains { mention in
                mismatch.passages.contains { $0.block == mention.passage.block && $0.range.overlaps(mention.passage.range) }
            }
        }.map(\.id)
        replies = [.bothRight] + mismatch.passages.map(Reply.notADate) + Self.always
    }

    private init(_ distance: OpenDistance, _ timeline: Timeline) {
        id = "from \(Self.name(distance.passage))"
        subject = .countedFrom(distance)
        about = []
        passages = [distance.passage]
        // A birth nobody wrote down has no words to count from.
        replies = distance.candidates.compactMap { timeline[$0]?.expression?.passage }.map(Reply.from) + [.notADate(distance.passage)] + Self.always
    }

    /// The paragraph and the words, not the position, which changes with every word before it.
    private static func name(_ passage: Passage) -> String { "\(passage.block) “\(passage.quote)”" }
}

extension Who {
    /// The person or place, if it is one with a card.
    var item: ItemID? { if case .item(let id) = self { id } else { nil } }
}
