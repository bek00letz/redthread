import ProjectModel
import ProjectSession
import StoryFacts
import StoryMemory
import StoryReading
import StoryTime

/// The card of one person or place: what the book says, each with its chapter and the words it comes from.
///
/// It is made from one reading and says nothing of its own. The words are the author's.
public struct StoryCard: Hashable, Sendable, Identifiable {
    /// The one the reading knows them by now. A card stays open under the one it was opened with.
    public let id: ItemID
    public let name: String
    public let kind: FoundKind
    /// "Person"
    public let line: String
    public let rows: [Row]
    /// One at a time.
    public let question: CardQuestion?
    /// What the author can say about whoever this is.
    public let corrections: [Correction]
    /// What selected words can be added as.
    public let kinds: [Choice]

    public enum Row: Hashable, Sendable, Identifiable {
        case heading(String)
        /// The author's words, and where they are.
        case words(Words)
        /// Another card.
        case card(ItemID, name: String, heading: String)
        case note(String)
        /// What the author said about words that are gone.
        case lost(LostWords)

        public enum ID: Hashable, Sendable {
            case heading(String), fact(Fact.ID), name(String), card(ItemID, String), note(String), lost(DecisionID)
        }

        public var id: ID {
            switch self {
            case .heading(let title): .heading(title)
            case .words(let words): words.id
            case .card(let id, _, let heading): .card(id, heading)
            case .note(let words): .note(words)
            case .lost(let words): .lost(words.id)
            }
        }
        /// Whether it leads somewhere, or something can be done about it.
        public var leadsOn: Bool {
            switch self {
            case .words, .card, .lost: true
            case .heading, .note: false
            }
        }
    }

    public struct Words: Hashable, Sendable {
        public let id: Row.ID
        public let text: String
        /// "Chapter 3 · The ledger"
        public let line: String
        /// The whole sentence, for pointing at the words.
        public let sentence: String
        public let place: Place
        /// The same words again.
        public let alsoAt: [Place]
        /// The author said so, and the reading didn't.
        public let isAuthors: Bool
        public let corrections: [Correction]
        /// What sort of fact it can be said to be. Empty for a name.
        public let kinds: [Choice]
    }

    /// Where words are in the text as it is now.
    public struct Place: Hashable, Sendable {
        /// Nil when the words are gone. The next reading knows.
        public let passage: Passage?
        public let section: SectionID
        public let chapter: String
        /// The paragraph was changed after it was read, so all of this may be about to change.
        public let isBeingReadAgain: Bool
    }

    /// Something the author can say without being asked.
    public struct Correction: Hashable, Sendable {
        public enum Answer: Hashable, Sendable { case fact(FactAnswer), who(AuthorAnswer) }
        public let title: String
        public let answer: Answer
    }

    public struct Choice: Hashable, Sendable {
        public let title: String
        public let kind: FactKind
        public let isChosen: Bool
    }
}

extension StoryCard {
    /// - Parameters:
    ///   - id: any identity whoever it is ever had.
    ///   - questions: what is left to ask about them.
    ///   - lost: what the author said about words that are gone. Only what is about this one is shown.
    ///   - asked: the question that is on the card already. It stays for as long as it is open.
    ///   - follow: where words of the reading are now.
    ///   - chapter: what a section is called in the sidebar.
    /// - Returns: nil if nobody in the reading is this one.
    public init?(
        _ id: ItemID, in reading: BookReading, questions: [BookQuestion], lost: [LostAnswer] = [], asked: BookQuestion.ID? = nil,
        follow: (Passage) -> FollowedPassage, chapter: (SectionID) -> String
    ) {
        guard let entity = reading.entity(id) else { return nil }
        self.id = entity.id
        name = entity.title
        kind = entity.kind
        line = CardWords.title(entity.kind)
        var first: CardQuestion?
        for question in questions.filter({ $0.id == asked }) + questions where first == nil {
            first = CardQuestion(question, on: entity, in: reading, follow: follow, chapter: chapter)
        }
        question = first

        func place(_ passage: Passage, _ section: SectionID) -> Place {
            let now = follow(passage), section = now.section ?? section
            return Place(passage: now.passage, section: section, chapter: chapter(section), isBeingReadAgain: now.isBeingReadAgain)
        }
        var known: EntityKind?
        if case .known(let kind) = entity.kind { known = kind }
        let table = KindRow.standard.filter { $0.about == known }
        kinds = table.map { Choice(title: CardWords.title($0.kind), kind: $0.kind, isChosen: false) }

        func row(_ fact: Fact) -> Row {
            let first = place(fact.words, fact.section)
            var corrections: [Correction] = []
            if let now = first.passage {
                corrections = [
                    Correction(title: "Not about \(entity.called)", answer: .fact(.notAbout(now, entity.id))),
                    Correction(title: "Says nothing about anyone", answer: .fact(.notAFact(now))),
                ]
            }
            let isAuthors = fact.judgement.certainty == .certain
            return .words(Words(
                id: .fact(fact.id), text: fact.words.quote.string,
                line: Self.line(fact, reading, first.chapter, isAuthors: isAuthors), sentence: fact.sentence.quote.string,
                place: first, alsoAt: fact.alsoAt.map { place($0, reading.section(of: $0) ?? fact.section) }, isAuthors: isAuthors, corrections: corrections,
                kinds: first.passage == nil ? [] : table.map { Choice(title: CardWords.title($0.kind), kind: $0.kind, isChosen: $0.kind == fact.kind) }
            ))
        }

        var rows: [Row] = []
        let facts = reading.facts(about: entity.id)
        /// The order of the table, and after it whatever a newer version knows.
        let order = table.map(\.kind) + facts.map(\.kind).filter { kind in !table.contains { $0.kind == kind } }.uniqued()
        for kind in order {
            var part = facts.filter { $0.kind == kind }.map(row)
            // What it is inside of, and what is inside of it, have cards themselves.
            let ties = reading.record.containments
            let others = kind == .inside ? ties.filter { $0.inner == entity.id }.map(\.outer) : kind == .holds ? ties.filter { $0.outer == entity.id }.map(\.inner) : []
            let title = CardWords.title(kind)
            part = others.uniqued().compactMap { reading.entity($0) }.map { .card($0.id, name: $0.title, heading: title) } + part
            if !part.isEmpty { rows += [.heading(title)] + part }
        }
        if rows.isEmpty { rows.append(.note(entity.kind == .unknown ? "Facts come once it’s clear what this is." : "No facts found yet.")) }
        let notFound = known == .place ? reading.facts.notFound(about: entity.id).map { CardWords.title($0).lowercased() } : []
        if !notFound.isEmpty { rows.append(.note("Nothing found about \(CardWords.list(notFound, .or)).")) }

        rows.append(.heading(entity.names.count == 1 ? "Name" : "Names"))
        rows += entity.names.enumerated().map { index, name in
            // Of all mentions only this name's, or the first one if it is written differently everywhere.
            let mention = entity.mentions.first { $0.passage.quote.string == name.text }
            guard let mention else { return .note(name.text) }
            let there = place(mention.passage, mention.section)
            return .words(Words(
                id: .name(name.text), text: name.text, line: "First in \(there.chapter)",
                sentence: reading.sentence(around: mention.passage).map { $0.before + $0.words + $0.after } ?? name.text, place: there, alsoAt: [],
                isAuthors: false,
                corrections: index == 0 || !entity.isNamed ? [] : [
                    Correction(title: "\(CardWords.quoted(name.text)) is somebody else", answer: .who(.different(name.text, entity.label, in: entity.world))),
                ], kinds: []
            ))
        }
        let gone = lost.filter { $0.about == entity.id }.map { Row.lost(LostWords($0, in: reading, isOnCard: true)) }
        self.rows = rows + (gone.isEmpty ? [] : [.heading(CardWords.gone)] + gone)

        // Who is only known by words such as "her father" is not known by a name that could be settled everywhere.
        corrections = !entity.isNamed ? [] : [
            entity.kind == .known(.person) ? nil : Correction(title: "This is a person", answer: .who(.kind(entity.label, .person, in: entity.world))),
            entity.kind == .known(.place) ? nil : Correction(title: "This is a place", answer: .who(.kind(entity.label, .place, in: entity.world))),
            Correction(title: "This is no person and no place", answer: .who(.notAName(entity.label, in: entity.world))),
        ].compactMap { $0 }
    }

    /// Where it is, and who says so if it isn't the story itself.
    private static func line(_ fact: Fact, _ reading: BookReading, _ chapter: String, isAuthors: Bool) -> String {
        var parts: [String] = []
        if isAuthors { parts.append("You said so") }
        if fact.isEarlier { parts.append("Earlier") }
        if case .said(let who) = fact.saying {
            parts.append("\(who.flatMap(reading.entity(who:))?.title ?? "Somebody") says so")
        }
        return (parts + [chapter]).joined(separator: " · ")
    }
}

extension BookReading {
    fileprivate func entity(who: Who) -> StoryEntity? { if case .item(let id) = who { entity(id) } else { nil } }

    /// The sentence these words are in, as it was read.
    func sentence(around passage: Passage, lead: Int = .max) -> FoundSentence? {
        project.passage(in: passage.block, 0..<Int.max).map { FoundSentence(around: passage.range, in: $0.quote, lead: lead) }
    }
}

extension Sequence where Element: Hashable {
    func uniqued() -> [Element] {
        var seen: Set<Element> = []
        return filter { seen.insert($0).inserted }
    }
}

extension Passage {
    /// Without the spaces around the words, which come along when words are selected. Nil if there are no words.
    public var trimmed: Passage? {
        let text = Array(quote.string.utf16)
        func isEmpty(_ unit: UInt16) -> Bool { Unicode.Scalar(unit).map { $0.properties.isWhitespace || $0 == "\u{FFFC}" } ?? false }
        guard let first = text.firstIndex(where: { !isEmpty($0) }), let last = text.lastIndex(where: { !isEmpty($0) }) else { return nil }
        let low = range.lowerBound + first
        return Passage(block: block, range: low..<(low + last - first + 1), quote: ExactString(String(decoding: text[first...last], as: UTF16.self)))
    }
}
