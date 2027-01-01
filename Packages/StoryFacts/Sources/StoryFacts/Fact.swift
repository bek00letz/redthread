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

/// What somebody who read the book concludes from its words, such as "short" from "took her boots from the rack for children".
/// Never the author's words, and never shown without them.
public struct Conclusion: Hashable, Sendable {
    public let text: String

    /// - Returns: nil if there is nothing in it.
    public init?(_ text: String) {
        self.text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if key.isEmpty { return nil }
    }

    /// "Short." and "short" are one conclusion.
    public var key: String { text.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)) }
    public static func == (one: Self, two: Self) -> Bool { one.key == two.key }
    public func hash(into hasher: inout Hasher) { hasher.combine(key) }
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
        /// Two conclusions from the same words are two facts.
        public var conclusion: Conclusion?
    }

    public var id: ID
    public var section: SectionID
    public var world: WorldID
    /// Whose it is. Nil when that isn't certain. Then it is a question about `candidates`.
    public var owner: Who?
    /// Whose it may be, the nearest first. Empty when there is an owner.
    public var candidates: [Who]
    public var kind: FactKind
    /// What it says, if that isn't in the words themselves.
    public var conclusion: Conclusion? { id.conclusion }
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
    /// Where the same is said again in the same words, such as "her brother", or the same is concluded from others.
    public var alsoAt: [Passage]
    /// Which two people the words tie to each other.
    var kin: Kin?
}

/// "Her brother Tobin": who it is, whose, and the word for it. One of them may not be certain, until the author says so.
struct Kin: Hashable, Sendable {
    var who: ItemID?
    var whose: ItemID?
    var word: String
    /// Whether nothing beside the word shows that somebody only calls them that: "her dear brother".
    var isPlain: Bool

    func with(_ item: ItemID) -> Kin {
        guard who != item, whose != item else { return self }
        var kin = self
        if who == nil { kin.who = item } else if whose == nil { kin.whose = item }
        return kin
    }
}

/// Two facts about one person or place that can't both be true at once. A question for the author, never an error.
public struct Pair: Hashable, Sendable {
    public var first: Fact
    public var second: Fact
}

/// Something the author said about facts. Answers always win. They name passages, so they hold after a new reading.
///
/// With a conclusion, an answer is only about what was concluded from the words. The words and whatever else is concluded
/// from them stay.
public enum FactAnswer: Hashable, Sendable {
    /// These words say this about this person or place. Also for words the reading passed over.
    case fact(Passage, of: ItemID, FactKind, Conclusion? = nil)
    /// These words are about somebody else.
    case notAbout(Passage, ItemID, Conclusion? = nil)
    /// These words say nothing about anyone. Dismissed for good.
    case notAFact(Passage, Conclusion? = nil)
    /// These don't match, and both are right.
    case bothRight(Passage, Passage, Conclusion? = nil, Conclusion? = nil)
}

extension Fact {
    /// Whether nobody knows yet whose it is, so that whoever does settles it, the author or a model. It may be somebody the rules
    /// never thought of, such as a stranger who only says his name later. "I" may be anybody with a name.
    var isOpen: Bool { if case .item? = owner { false } else { true } }

    /// Whether a no about these words is about this fact.
    ///
    /// Words that say nothing leave nothing to conclude from them either. What was concluded from more than those words stays.
    public func isDenied(at place: Passage, _ conclusion: Conclusion?) -> Bool {
        guard words.block == place.block, words.range.overlaps(place.range) else { return false }
        return self.conclusion == conclusion || conclusion == nil && place.range.contains(words.range)
    }
}
