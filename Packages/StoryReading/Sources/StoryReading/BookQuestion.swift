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
    /// What can be answered. Only what the project file has a place for is here, besides `later`.
    public let replies: [Reply]
}

/// What the author says to a question.
public enum Reply: Hashable, Sendable {
    case yes, no
    /// This one of those it may be.
    case one(ItemID)
    case kind(EntityKind)
    /// This is no person and no place.
    case notAName
    /// Everyone called this is one. For two people with one name, see `BookReader.separate`.
    case onlyOne
    /// These two don't match, and that's how it should be.
    case bothRight
    /// These words say nothing about anyone.
    case saysNothing
    /// Not now. It is back when the project is opened again, because the file has no place for it yet.
    case later
}

extension BookQuestion {
    static func all(_ record: StoryRecord, _ facts: FactReading, _ timeline: Timeline) -> [BookQuestion] {
        record.questions.map { BookQuestion($0, record) } + facts.questions.map(BookQuestion.init) + facts.pairs.map(BookQuestion.init)
            + timeline.mismatches.map { BookQuestion($0, record) } + timeline.openDistances.map(BookQuestion.init)
    }

    private init(_ question: MemoryQuestion, _ record: StoryRecord) {
        func isNamed(_ id: ItemID) -> Bool { record.entity(id)?.isNamed ?? false }
        id = question.id
        subject = .who(question)
        passages = question.evidence
        switch question.subject {
        case .same(let one, let two):
            about = [one, two]
            // "Her father" is somebody else in the next chapter, so no is nothing that could be said about the words.
            replies = isNamed(one) && isNamed(two) ? [.yes, .no] : [.yes]
        case .which(let one, let options):
            about = [one] + options
            replies = options.map(Reply.one) + [.no]
        case .kind(let one):
            about = [one]
            replies = [.kind(.person), .kind(.place), .notAName]
        case .shared(let one):
            about = [one]
            replies = [.onlyOne]
        case .inside(let inner, let outer):
            about = [inner, outer]
            replies = [.yes, .no]
        }
    }

    private init(_ fact: Fact) {
        id = "whose \(Self.name(fact.words)) \(fact.id.number)"
        subject = .whose(fact)
        about = fact.candidates.compactMap(\.item)
        passages = [fact.words, fact.sentence]
        replies = [.saysNothing]
    }

    private init(_ pair: Pair) {
        id = "facts \(Self.name(pair.first.words)) \(Self.name(pair.second.words))"
        subject = .twoFacts(pair)
        about = pair.first.owner?.item.map { [$0] } ?? []
        passages = [pair.first.words, pair.second.words]
        replies = [.bothRight]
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
        replies = [.bothRight]
    }

    private init(_ distance: OpenDistance) {
        id = "from \(Self.name(distance.passage))"
        subject = .countedFrom(distance)
        about = []
        passages = [distance.passage]
        replies = []
    }

    /// The paragraph and the words, not the position, which changes with every word before it.
    private static func name(_ passage: Passage) -> String { "\(passage.block) “\(passage.quote)”" }
}

extension Who {
    /// The person or place, if it is one with a card.
    var item: ItemID? { if case .item(let id) = self { id } else { nil } }
}
