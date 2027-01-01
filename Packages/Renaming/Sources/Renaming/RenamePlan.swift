import ProjectModel
import StoryMemory

/// What changes, and to what, if someone or somewhere is called something else from now on. A plan changes nothing
/// itself: the app shows it, and applies what the author ticked.
public struct RenamePlan: Sendable {
    /// Why an entry is in its group.
    public enum Reason: Hashable, Sendable {
        // Sure
        /// The author settled that these words mean this person or place.
        case author
        /// Everyone written this way is this one, and nothing else makes it sure: see `settled` in `Renamer.plan`.
        case everyone
        /// The name on its own card, or in an answer about it.
        case itsOwnName

        // Look at these
        /// The memory thinks so, for these reasons.
        case memory(Judgement)
        /// The memory finds nobody here.
        case notInMemory
        /// A title, a note or a card, which the memory doesn't read.
        case notRead
        /// Others have this name too.
        case sharedWith([ItemID])
        /// "The Vances"
        case family
        /// "M. Vance". The initial is listed with what a new name breaks.
        case afterInitial
        /// "Mrs. Vance" or "Aunt Marta", where only the name without the title was given a new one.
        case afterTitle
        /// This person or place has this name too, and the author wasn't asked what becomes of it. There are no new words.
        case notAsked
        /// "In Marta", "went to Marta", or a name that is also a well-known place, such as "Paris"
        case mayBeAPlace
        /// The same for a place with a person's name.
        case mayBeAPerson
        /// "Jack of all trades"
        case mayBeASaying
        /// "The Marta", "a Marta", "a good Marta"
        case afterArticle
        /// "Aboard Marta", "a boat called Marta", "Marta, a ship of ten tons"
        case mayBeAThing
        /// "Another Marta", "old Marta", "Marta the elder"
        case mayBeAnother
        /// "Marta soup"
        case beforeANoun
        /// Beside another word with a capital: "Marta Point", "Marta & Sons"
        case besideAName
        /// "Marta-like"
        case hyphenated
        /// "MartaVance" and "@Marta"
        case joined
        /// In italics by itself, as ships and titles are.
        case inItalics
        /// In quotation marks by itself.
        case inQuotes
        /// In a paragraph set as a quote. It may be a letter from the story or somebody else's words.
        case quoted
        /// Bold or italic begins or ends inside a word.
        case marksInside
        case acrossALine
        /// Not with the capitals, spaces or hyphens the name has.
        case writtenDifferently
        /// In "James' hat" the mark may also close a quotation.
        case mayBeAPossessive
        /// The author of the book has this name.
        case authorsName
        /// The rules don't know this language.
        case language(LanguageTag)
        /// This Mac can't tell people from places in this language yet, so nothing is sure unless the author points at it.
        case noWordData(LanguageTag)
        /// In this language names take endings, and only the author knows the new one. There are no new words.
        case mayHaveAnEnding

        // Left alone
        /// The author said these words mean someone else.
        case someoneElse(ItemID)
        /// Part of a longer name, such as "Vance Street" or "Bo Vance". Nil if the memory doesn't know whose. It is left
        /// alone only if the author has a card for that one, or the words can't be this person. Otherwise it is to look at.
        case partOfAnotherName(ItemID?)
        /// "Rosemary"
        case insideAnotherWord
        /// "She rose"
        case withoutCapital
        /// "5 May"
        case date
        /// The author keeps this form.
        case kept
        /// A dedication or the like, where names are real people's.
        case outsideTheStory
        case anotherWorld
    }

    public struct Entry: Hashable, Sendable, Identifiable {
        public struct ID: Hashable, Sendable {
            public var place: TextPlace
            public var from: Int

            public init(place: TextPlace, from: Int) {
                self.place = place
                self.from = from
            }
        }

        public var id: ID { ID(place: place, from: range.lowerBound) }
        public var place: TextPlace
        public var section: SectionID?
        /// UTF-16 positions in the text at that place.
        public var range: Range<Int>
        public var old: String
        /// The author may write something else here. Nil changes nothing.
        public var new: String?
        public var reasons: [Reason]
        /// The words that differ, so what stays between them keeps its marks and line breaks.
        var parts: [Project.NameChange.Part]
        var suggested: String?

        /// Nil for a title, a note or a card.
        public var passage: Passage? {
            if case .block(let block) = place { Passage(block: block, range: range, quote: ExactString(old)) } else { nil }
        }
    }

    public let name: NewName
    /// In reading order, as the others. The app may tick these from the start.
    public internal(set) var sure: [Entry] = []
    /// In the author's own notes: about a scene, a person or a place, and on the pinboard. The app may tick these from the start
    /// as well, and shows them apart, because they are no text of the book.
    public internal(set) var ownNotes: [Entry] = []
    /// Only the author can say.
    public internal(set) var look: [Entry] = []
    /// Seen and not touched, with the reason. The author can still tick one.
    public internal(set) var leftAlone: [Entry] = []
    /// Those of them where a name of theirs that gets no new one stands in the text, such as a nickname.
    public var kept: [Entry] { leftAlone.filter { $0.reasons == [.kept] && $0.passage != nil } }
    /// What the new name breaks around it. Never changed.
    public internal(set) var nearby: [Nearby] = []

    let project: Project

    public enum Failure: Error, Hashable, Sendable {
        /// The project is no longer what the plan was made for. Make a new plan.
        case projectChanged
    }

    /// Applies the entries the author agreed to, all or none. Call it inside `ProjectSession.largeChange`.
    /// - Parameter before: what else belongs to the change and speaks of the words as they still are, such as who is meant by them.
    public func apply(_ entries: [Entry], to project: inout Project, before: (inout Project) -> Void = { _ in }) throws {
        guard project == self.project else { throw Failure.projectChanged }
        before(&project)
        try project.rename(changes(entries))
    }

    /// What becomes of the words, one for each place in the text.
    public func changes(_ entries: [Entry]) -> [Project.NameChange] {
        let texts = Dictionary(project.texts.map { ($0.place, $0.text) }, uniquingKeysWith: { first, _ in first })
        return Dictionary(grouping: entries.filter { $0.new != nil }, by: \.place).compactMap { place, entries in
            texts[place].map { was in
                .init(place, was: was, parts: entries.sorted { $0.range.lowerBound < $1.range.lowerBound }.flatMap { entry in
                    entry.new == entry.suggested ? entry.parts : [.init(entry.range, ExactString(entry.new ?? ""))]
                })
            }
        }
    }
}

/// Something near the name that a new one breaks.
public struct Nearby: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// "A Marta", when the new name begins with a vowel, or the other way round.
        case article
        /// "Five letters", or how it is spelled.
        case letters
        case spelledOut
        case initials
        /// At the end of a line of verse, or beside "rhymes".
        case rhyme
        /// The same word without a capital close by, as in "Rose rose".
        case wordplay
        /// "Her namesake", "named after", "short for"
        case namesake
        /// Names in alphabetical order that no longer are.
        case order
        /// Somebody or somewhere else has this name, or one nearly the same.
        case sameName(ItemID), similarName(ItemID)
        /// The new name is already in the text, and the memory knows nobody by it.
        case alreadyWritten
    }

    public var kind: Kind
    public var place: TextPlace?
    public var section: SectionID?
    public var range: Range<Int>
    public var words: String
}
