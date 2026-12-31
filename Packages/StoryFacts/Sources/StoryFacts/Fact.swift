import ProjectModel
import StoryMemory
import StoryTime

/// What a fact is about. The list is open: a kind is a row in `KindRow.standard`, not code.
public struct FactKind: OpenName {
    public let name: ExactString
    public init(name: ExactString) { self.name = name }

    // People
    public static let looks: FactKind = "looks"
    public static let body: FactKind = "body"
    public static let work: FactKind = "work"
    public static let ties: FactKind = "ties"
    public static let belongings: FactKind = "belongings"
    public static let habits: FactKind = "habits"
    public static let origin: FactKind = "origin"
    public static let home: FactKind = "home"
    // Places
    public static let whatItIs: FactKind = "is"
    public static let inside: FactKind = "inside"
    public static let holds: FactKind = "holds"
    public static let look: FactKind = "look"
    public static let light: FactKind = "light"
    public static let sound: FactKind = "sound"
    public static let smell: FactKind = "smell"
}

/// One kind of fact, and how a model is told what belongs to it.
public struct KindRow: Hashable, Sendable {
    public var kind: FactKind
    public var about: EntityKind
    /// Plain words for what belongs here, with commas between them. A model may answer with any of them.
    public var means: String
    /// Whether a place card says so when the book has nothing of this kind.
    public var isSense: Bool
    /// Whether the story can change it. What was so all along, and is only told later, is not.
    public var canChange: Bool

    public init(_ kind: FactKind, _ about: EntityKind, _ means: String, isSense: Bool = false, canChange: Bool = true) {
        self.kind = kind
        self.about = about
        self.means = means
        self.isSense = isSense
        self.canChange = canChange
    }

    public static let standard = [
        KindRow(.looks, .person, "face, hair, build, clothes"),
        KindRow(.body, .person, "health, injuries, strength, senses"),
        KindRow(.work, .person, "a job, a trade, a rank"),
        KindRow(.ties, .person, "family, marriage, friends", canChange: false),
        KindRow(.belongings, .person, "things or animals they own or carry"),
        KindRow(.habits, .person, "what they often or never do, character, taste"),
        KindRow(.origin, .person, "where they were born or come from", canChange: false),
        KindRow(.home, .person, "where they live"),
        KindRow(.whatItIs, .place, "what sort of place it is"),
        KindRow(.inside, .place, "what it is inside of"),
        KindRow(.holds, .place, "rooms, furniture, things in it"),
        KindRow(.look, .place, "colour, size, shape, what it is made of", isSense: true),
        KindRow(.light, .place, "bright, dark, lamps", isSense: true),
        KindRow(.sound, .place, "noise, silence", isSense: true),
        KindRow(.smell, .place, "smells", isSense: true),
    ]
}

/// How the book says something.
public enum Saying: Hashable, Sendable {
    /// The story itself says so.
    case told
    /// Somebody says, writes or thinks so, and may be wrong or lying. Nil when it isn't clear who.
    case said(by: Who?)
}

/// Something the book says about a person or a place.
public struct Fact: Hashable, Sendable, Identifiable {
    /// The same in the next reading as long as the words and whose they are stay the same.
    public struct ID: Hashable, Sendable {
        public var block: BlockID
        public var words: ExactString
        /// Which time these words appear in the paragraph.
        public var number: Int
        public var owner: Who?
    }

    public var id: ID
    public var section: SectionID
    public var world: WorldID
    /// Whose it is. Nil when that isn't certain. Then it is a question about `candidates`.
    public var owner: Who?
    /// Whose it may be, the nearest first. Empty when there is an owner.
    public var candidates: [Who]
    public var kind: FactKind
    /// The author's own words, and where they are.
    public var words: Passage
    /// The whole sentence around them.
    public var sentence: Passage
    public var saying: Saying
    /// Told as already past there: "had been a baker", "used to wear".
    public var isEarlier: Bool
    /// Never certain unless the author said so.
    public var judgement: Judgement
    /// The last point on the timeline before these words in the same chapter, if there is one.
    public var when: MomentID?
    /// Where the same is said again in the same words, such as "her brother".
    public var alsoAt: [Passage]
}

/// Two facts about one person or place that can't both be true at once. A question for the author, never an error.
public struct Pair: Hashable, Sendable {
    public var first: Fact
    public var second: Fact
}

/// Something the author said about facts. Answers always win. They name passages, so they hold after a new reading.
public enum FactAnswer: Hashable, Sendable {
    /// These words say this about this person or place. Also for words the reading passed over.
    case fact(Passage, of: ItemID, FactKind)
    /// These words are about somebody else.
    case notAbout(Passage, ItemID)
    /// These words say nothing about anyone. Dismissed for good.
    case notAFact(Passage)
    /// These don't match, and both are right.
    case bothRight(Passage, Passage)
}
