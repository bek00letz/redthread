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
    /// The one the reading knows them by now. A card stays open under the one it was opened with. Whoever tells the book by "I" has
    /// a card too, also as long as nobody knows who that is.
    public let id: Who
    /// Nil for a narrator nobody knows. Nothing can be kept about them but who they are.
    public var item: ItemID? { id.item }
    public let name: String
    public let kind: FoundKind
    /// "Person"
    public let line: String
    public let rows: [Row]
    /// Every scene they are in, also those the card doesn't show yet.
    public let scenes: [Scene]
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
        /// A scene they are in.
        case scene(Scene)
        /// Nothing is said of them for long after that scene.
        case away(String, after: String)
        /// Shows all of them, or only a few again.
        case allScenes(Int, areShown: Bool)
        /// What the author said about words that are gone.
        case lost(LostWords)

        public enum ID: Hashable, Sendable {
            case heading(String), fact(Fact.ID), name(String), card(ItemID, String), note(String), lost(DecisionID)
            case scene(String), away(String), allScenes
            /// Words that say what somebody is to this other one.
            case tie(ItemID, String)
        }

        public var id: ID {
            switch self {
            case .heading(let title): .heading(title)
            case .words(let words): words.id
            case .card(let id, let name, let heading): .card(id, "\(heading) \(name)")
            case .note(let words): .note(words)
            case .scene(let scene): .scene(scene.id)
            case .away(_, let scene): .away(scene)
            case .allScenes: .allScenes
            case .lost(let words): .lost(words.id)
            }
        }
        /// Whether it leads somewhere.
        public var leadsOn: Bool {
            switch self {
            case .words, .card, .scene, .allScenes: true
            case .heading, .note, .lost, .away: false
            }
        }
    }

    public struct Words: Hashable, Sendable {
        public let id: Row.ID
        /// The author's words, or what is concluded from them.
        public let text: String
        /// "Chapter 3 · The ledger", and above it the author's words if the text isn't theirs.
        public let line: String
        public let conclusion: Conclusion?
        /// The whole sentence, for pointing at the words.
        public let sentence: String
        public let place: Place
        /// The same words again.
        public let alsoAt: [Place]
        /// The story gets there after the point the author is at.
        public let isLater: Bool
        /// The author said so, and the reading didn't.
        public let isAuthors: Bool
        public let corrections: [Correction]
        /// What sort of fact it can be said to be. Empty for a name.
        public let kinds: [Choice]
        /// The name that Find looks for, where the row is about one.
        public var name: String?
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
        public enum Answer: Hashable, Sendable {
            case facts([FactAnswer]), who(AuthorAnswer), family(FamilyAnswer)
            /// Show the places where the name stands: `BookReader.separation(of:)`.
            case tellApart(ItemID)
            /// Whom is still to be chosen, from `BookReading.sameAs(_:chapter:)`.
            case sameAs(ItemID)
            /// These two are one, or everybody with this name is if there is no second: `BookReader.join(_:with:)`.
            case join(ItemID, with: ItemID?)
            /// Who tells this section. Whom is still to be chosen, from `BookReading.mayTell(_:chapter:)`.
            case teller(SectionID)
            /// Somebody else tells this section: `BookReader.keepApart(_:)`.
            case tellsApart(SectionID)
        }
        public let title: String
        public let answer: Answer
    }

    public struct Choice: Hashable, Sendable {
        public let title: String
        public let kind: FactKind
        public let isChosen: Bool

        /// What sort of fact there is about somebody or somewhere. Nothing as long as nobody knows which of the two it is.
        static func all(about entity: StoryEntity, chosen: FactKind? = nil) -> [Choice] {
            KindRow.standard.filter { .known($0.about) == entity.kind }.map { Choice(title: CardWords.title($0.kind), kind: $0.kind, isChosen: $0.kind == chosen) }
        }
    }
}

extension StoryCard.Words {
    /// What VoiceOver says first, for what others see by the heading and the colour.
    public var spoken: String? { isLater ? CardWords.later : nil }
    /// Everywhere these words are now. A row is one fact however often the book says it, so an answer is about all of them.
    public var passages: [Passage] { ([place] + alsoAt).compactMap(\.passage) }
}

extension StoryCard {
    public init?(
        _ id: ItemID, in reading: BookReading, questions: [BookQuestion], lost: [LostAnswer] = [], at point: SectionID? = nil, showsAllScenes: Bool = false,
        follow: (Passage) -> FollowedPassage, times: (String) -> Int? = { _ in nil }, chapter: (SectionID) -> String
    ) { self.init(of: .item(id), in: reading, questions: questions, lost: lost, at: point, showsAllScenes: showsAllScenes, follow: follow, times: times, chapter: chapter) }

    /// - Parameters:
    ///   - who: under any identity they ever had.
    ///   - questions: what may be asked about them now. The first one that can be is on the card.
    ///   - lost: what the author said about words that are gone. Only what is about this one is shown.
    ///   - point: the section the author is at. What changes after it is shown apart.
    ///   - showsAllScenes: and not only the last few up to there.
    ///   - follow: where words of the reading are now.
    ///   - times: how often Find finds a name in the whole project. Nil as long as nobody has counted.
    ///   - chapter: what a section is called in the sidebar.
    /// - Returns: nil if nobody in the reading is this one.
    public init?(
        of who: Who, in reading: BookReading, questions: [BookQuestion], lost: [LostAnswer] = [], at point: SectionID? = nil, showsAllScenes: Bool = false,
        follow: (Passage) -> FollowedPassage, times: (String) -> Int? = { _ in nil }, chapter: (SectionID) -> String
    ) {
        let who = reading.current(who), told = reading.told(by: who), found = who.item.flatMap(reading.entity)
        guard found != nil || who.item == nil && !told.isEmpty else { return nil }
        id = who
        name = found.map(reading.title) ?? CardWords.narrator
        kind = found?.kind ?? .known(.person)
        line = [CardWords.title(kind), found.flatMap(reading.difference), CardWords.tells(told, in: reading, chapter)].compactMap(\.self).joined(separator: " · ")
        var first: CardQuestion?
        for question in questions where first == nil {
            guard let entity = found else { break }
            first = CardQuestion(question, on: entity, in: reading, follow: follow, chapter: chapter)
        }
        question = first

        func place(_ passage: Passage, _ section: SectionID) -> Place {
            let now = follow(passage), section = now.section ?? section
            return Place(passage: now.passage, section: section, chapter: chapter(section), isBeingReadAgain: now.isBeingReadAgain)
        }
        var known: EntityKind?
        if case .known(let kind) = kind { known = kind }
        let table = KindRow.standard.filter { $0.about == known }
        kinds = found.map { Choice.all(about: $0) } ?? []

        func row(_ fact: Fact, isLater: Bool = false) -> Row {
            let first = place(fact.words, fact.section)
            let isAuthors = fact.judgement.certainty == .certain
            let alsoAt = fact.alsoAt.map { place($0, reading.section(of: $0) ?? fact.section) }, now = ([first] + alsoAt).compactMap(\.passage)
            let corrections = first.passage == nil ? [] : [
                found.map { one in Correction(title: "Not about \(reading.called(one, chapter))", answer: .facts(now.map { .notAbout($0, one.id, fact.conclusion) })) },
                Correction(title: "This was misread", answer: .facts(now.map { .notAFact($0, fact.conclusion) })),
            ].compactMap(\.self)
            let words = fact.words.quote.string, line = Self.line(fact, reading, first.chapter, isAuthors: isAuthors, isLater: isLater)
            return .words(Words(
                id: .fact(fact.id), text: fact.conclusion.map(CardWords.title) ?? words,
                line: fact.conclusion == nil ? line : "\(CardWords.concluded(from: words))\n\(line)", conclusion: fact.conclusion, sentence: fact.sentence.quote.string,
                place: first, alsoAt: alsoAt, isLater: isLater,
                isAuthors: isAuthors, corrections: corrections, kinds: first.passage == nil ? [] : found.map { Choice.all(about: $0, chosen: fact.kind) } ?? []
            ))
        }

        var rows: [Row] = []
        let family = found.map { reading.family(of: $0.id) } ?? []
        let order = StoryOrder(reading.project.outline), all = reading.facts.facts(about: who)
        // People and places change as the story goes on. What is told as already past was so before.
        let changing = Set(table.filter(\.canChange).map(\.kind))
        let later = all.filter { changing.contains($0.kind) && !$0.isEarlier && order.isAfter($0.section, point) }
        let facts = all.filter { !later.contains($0) }
        func familyRows(_ facts: [Fact], _ title: String) -> [Row] {
            var left = facts, rows: [Row] = []
            for one in family {
                rows.append(.card(one.id, name: CardWords.row(reading.entity(one.id).map(reading.title) ?? "", one.relative), heading: title))
                let mine = left.filter { fact in one.tie.quotes.contains { quote in ([fact.words] + fact.alsoAt).contains { $0.isAt(quote) } } }
                left.removeAll(where: mine.contains)
                rows += mine.map { row($0) }
                // "Mrs. John Vance" is on the row above already.
                let names = Set([found, reading.entity(one.id)].compactMap(\.self).flatMap(\.names).map(\.text))
                let others = one.tie.quotes.filter { quote in
                    !names.contains(quote.quote.string) && !mine.contains { fact in ([fact.words] + fact.alsoAt).contains { $0.isAt(quote) } }
                }
                rows += others.reduce(into: [Passage]()) { kept, next in if !kept.contains(where: { $0.quote == next.quote }) { kept.append(next) } }.prefix(3).compactMap { quote in
                    guard let section = reading.section(of: quote) else { return nil }
                    let there = place(quote, section), words = quote.quote.string
                    return .words(Words(
                        id: .tie(one.id, words), text: words, line: there.chapter, conclusion: nil,
                        sentence: reading.sentence(around: quote).map { $0.before + $0.words + $0.after } ?? words, place: there, alsoAt: [], isLater: false,
                        isAuthors: false, corrections: [], kinds: []
                    ))
                }
            }
            return rows + left.map { row($0) }
        }
        /// The order of the table, and after it whatever a newer version knows.
        let kinds = table.map(\.kind) + facts.map(\.kind).filter { kind in !table.contains { $0.kind == kind } }.uniqued()
        for kind in kinds {
            var part = facts.filter { $0.kind == kind }.map { row($0) }
            // What it is inside of, and what is inside of it, have cards themselves.
            let ties = reading.record.containments
            let others = kind == .inside ? ties.filter { $0.inner == who.item }.map(\.outer) : kind == .holds ? ties.filter { $0.outer == who.item }.map(\.inner) : []
            let title = CardWords.title(kind)
            part = others.uniqued().compactMap { reading.entity($0) }.map { .card($0.id, name: reading.title($0), heading: title) } + part
            // Whom they have to do with, each with the words that say so. What only may be is a question.
            if kind == .ties { part = known == .person ? familyRows(facts.filter { $0.kind == kind }, title) : part }
            if !part.isEmpty { rows += [.heading(title)] + part }
        }
        if rows.isEmpty, later.isEmpty { rows.append(.note(kind == .unknown ? "Facts come once it’s clear what this is." : "No facts found yet.")) }
        let notFound = known == .place ? (found.map { reading.facts.notFound(about: $0.id) } ?? []).map { CardWords.title($0).lowercased() } : []
        if !notFound.isEmpty { rows.append(.note("Nothing found about \(CardWords.list(notFound, .or)).")) }

        if !later.isEmpty { rows += [.heading(CardWords.later)] + later.sorted { order.isAfter($1.section, $0.section) }.map { row($0, isLater: true) } }

        let followed = Self.scenes(of: who, in: reading, at: point, showsAll: showsAllScenes, place: place)
        scenes = followed.all

        // What the author can say about who tells it.
        var telling: [Correction] = []
        if let first = reading.sectionToName(who) {
            telling.append(Correction(title: found == nil ? "This is…" : told.count == 1 ? "Somebody else tells \(chapter(first))…" : "Somebody else is the narrator…", answer: .teller(first)))
        }
        if let point, told.count > 1, told.contains(point), reading.narration.begins(point, who) {
            telling.append(Correction(title: "Somebody else tells \(chapter(point))", answer: .tellsApart(point)))
        }
        guard let entity = found else {
            (self.rows, corrections) = (rows + (followed.rows.isEmpty ? [] : [.heading(CardWords.inTheBook)] + followed.rows), telling)
            return
        }

        let shared = reading.record.sharedName(of: entity.id)
        // "Old Tom" is over the card already. Of the names it is only "Tom".
        let names = shared == nil ? entity.names : entity.names.filter { name in entity.mentions.contains { $0.passage.quote.string.isSameName(as: name.text) } }
        let nameRows = names.enumerated().map { index, name -> Row in
            // Of all mentions only this name's, or the first one if it is written differently everywhere.
            let mention = entity.mentions.first { $0.passage.quote.string == name.text } ?? entity.mentions.first { $0.passage.quote.string.isSameName(as: name.text) }
            guard let mention else { return .note(name.text) }
            let there = place(mention.passage, mention.section)
            // Of a name that several have, nobody can say how often it is theirs.
            let line = CardWords.times(shared == nil ? times(name.text) : nil, first: there.chapter)
            return .words(Words(
                id: .name(name.text), text: names.count == 1 ? line : name.text, line: names.count == 1 ? "" : line, conclusion: nil,
                sentence: reading.sentence(around: mention.passage).map { $0.before + $0.words + $0.after } ?? name.text, place: there, alsoAt: [],
                isLater: false, isAuthors: false,
                corrections: index == 0 || !entity.isNamed || shared != nil ? [] : [
                    Correction(title: "\(CardWords.quoted(name.text)) is somebody else", answer: .who(.different(name.text, entity.label, in: entity.world))),
                ], kinds: [], name: name.text
            ))
        }
        // A single name is over the card already, so only where it stands is said, with the scenes.
        var inTheBook = followed.rows
        if names.count == 1, case .words = nameRows[0] { inTheBook.insert(nameRows[0], at: 0) }
        if !inTheBook.isEmpty { rows += [.heading(CardWords.inTheBook)] + inTheBook }
        if names.count > 1 { rows += [.heading("Names")] + nameRows }
        let gone = lost.filter { $0.about == entity.id }.map { Row.lost(LostWords($0, in: reading, isOnCard: true)) }
        self.rows = rows + (gone.isEmpty ? [] : [.heading(CardWords.gone)] + gone)

        // Who is only known by words such as "her father" is not known by a name that could be settled everywhere.
        // Of several with one name, only that can be said of the name: which one is which.
        if let shared {
            let others = shared.rest == entity.id ? [] : shared.people.filter { $0 != entity.id }.compactMap(reading.entity), thing = known == .place ? "place" : "person"
            corrections = [Correction(title: "Say which one is meant where…", answer: .tellApart(entity.id))]
                + others.map { Correction(title: "This is the same \(thing) as \(reading.called($0, chapter))", answer: .join(entity.id, with: $0.id)) }
                + (others.count == 1 ? [] : [Correction(title: "They are all one \(thing)", answer: .join(entity.id, with: nil))]) + telling
            return
        }
        // Each line is something the author says. None may read as if the app had found it out.
        let this = name
        corrections = !entity.isNamed ? [] : family.map { one in
            let sides = CardWords.sides(reading.entity(one.id).map(reading.title) ?? "", this, one.relative)
            let names = [one.tie.one, one.tie.two].map { reading.entity($0)?.label ?? "" }
            return Correction(title: "\(sides.who) isn’t \(sides.what)", answer: .family(FamilyAnswer(one.tie, called: names, isTrue: false)))
        } + [
            entity.kind == .known(.person) ? nil : Correction(title: "This is a person", answer: .who(.kind(entity.label, .person, in: entity.world))),
            entity.kind == .known(.place) ? nil : Correction(title: "This is a place", answer: .who(.kind(entity.label, .place, in: entity.world))),
            reading.sameAsTitle(entity.id).map { Correction(title: $0, answer: .sameAs(entity.id)) },
            // With a single place there is nothing to tell apart. How many they are is said on the page that opens.
            known == nil || entity.mentions.count < 2 ? nil : Correction(title: CardWords.another(entity.label, isPlace: known == .place), answer: .tellApart(entity.id)),
            Correction(title: "This is no person and no place", answer: .who(.notAName(entity.label, in: entity.world))),
        ].compactMap { $0 } + telling
    }

    /// That this is more than one, for where two things said of them don't match.
    public var tellApart: Correction? { corrections.first { if case .tellApart = $0.answer { true } else { false } } }

    /// Where it is, and who says so if it isn't the story itself.
    private static func line(_ fact: Fact, _ reading: BookReading, _ chapter: String, isAuthors: Bool, isLater: Bool) -> String {
        // The others stand under what they are about.
        var parts = isLater ? [CardWords.title(fact.kind)] : []
        if isAuthors { parts.append("You said so") }
        if fact.isEarlier { parts.append("Earlier") }
        if case .said(let who) = fact.saying {
            parts.append("\(who.flatMap(reading.entity(who:)).map(reading.title) ?? "Somebody") says so")
        }
        return (parts + [chapter]).joined(separator: " · ")
    }
}

extension BookReading {
    fileprivate func entity(who: Who) -> StoryEntity? { if case .item(let id) = who { entity(id) } else { nil } }

    /// The sentence these words are in, as it was read.
    public func sentence(around passage: Passage, lead: Int = .max) -> FoundSentence? {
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
    fileprivate func isAt(_ other: Passage) -> Bool { block == other.block && range.overlaps(other.range) }

    /// Without the spaces around the words, which come along when words are selected. Nil if there are no words.
    public var trimmed: Passage? {
        let text = Array(quote.string.utf16)
        func isEmpty(_ unit: UInt16) -> Bool { Unicode.Scalar(unit).map { $0.properties.isWhitespace || $0 == "\u{FFFC}" } ?? false }
        guard let first = text.firstIndex(where: { !isEmpty($0) }), let last = text.lastIndex(where: { !isEmpty($0) }) else { return nil }
        let low = range.lowerBound + first
        return Passage(block: block, range: low..<(low + last - first + 1), quote: ExactString(String(decoding: text[first...last], as: UTF16.self)))
    }
}

/// What comes after what in the story. What has no place in it yet comes neither before nor after anything.
struct StoryOrder {
    private let places: [SectionID: Int]
    init(_ outline: Outline) {
        let told = [OutlineZone.front, .body, .back].flatMap(outline.sections)
        places = Dictionary(told.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func isAfter(_ one: SectionID, _ other: SectionID?) -> Bool {
        guard let one = places[one], let other = other.flatMap({ places[$0] }) else { return false }
        return one > other
    }
}
